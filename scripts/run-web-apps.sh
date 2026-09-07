#!/usr/bin/env bash
# Start local services only when requested. All programs inherit the root user.
set -Eeuo pipefail

WEB_INSTALL_DIR="${WEB_INSTALL_DIR:-/opt/free-desktop/web-apps}"
WEB_BIND_ADDRESS="${WEB_BIND_ADDRESS:-127.0.0.1}"
WEB_STATE_DIR="${WEB_STATE_DIR:-/run/free-desktop-web}"
WEB_LOG_DIR="${WEB_LOG_DIR:-/var/log/free-desktop-web}"
SELF="$(readlink -f "${BASH_SOURCE[0]}")"
action="${1:-status}"
app="${2:-all}"
mkdir -p "$WEB_STATE_DIR" "$WEB_LOG_DIR"

settings() {
  case "$1" in
    vue) port="${VUE_PORT:-5173}"; route=/; wait_seconds=60;;
    react) port="${REACT_PORT:-5174}"; route=/; wait_seconds=60;;
    drawdb) port="${DRAWDB_PORT:-3000}"; route=/editor; wait_seconds=60;;
    stirling) port="${STIRLING_PORT:-8080}"; route=/; wait_seconds=180;;
    *) echo "Unknown app: $1" >&2; exit 2;;
  esac
  [[ "$port" =~ ^[0-9]+$ ]] && (( port > 0 && port < 65536 )) || { echo 'Invalid port' >&2; exit 2; }
  url="http://127.0.0.1:${port}${route}"
}

process_birth() {
  local raw
  local -a fields
  [[ -r "/proc/$1/stat" ]] || return 1
  raw="$(cat "/proc/$1/stat")"
  # The parenthesized command name can itself contain spaces (notably npm).
  read -r -a fields <<< "${raw##*) }"
  [[ "${2:-live}" == identity || "${fields[0]}" != Z ]] || return 1
  printf '%s\n' "${fields[19]}"
}

running() {
  local name="$1" pid born actual
  [[ -r "$WEB_STATE_DIR/$name.pid" ]] || return 1
  read -r pid born < "$WEB_STATE_DIR/$name.pid"
  [[ "$pid" =~ ^[0-9]+$ && -r "/proc/$pid/stat" ]] || return 1
  actual="$(process_birth "$pid")" || return 1
  [[ "$actual" == "$born" ]] && kill -0 "$pid" 2>/dev/null
}

group_has_live_members() {
  # Ignore the probe itself and zombies: zombies cannot retain services/ports.
  python3 - "$1" "${2:-0}" <<'PY'
import os
from pathlib import Path
import sys

group, excluded = map(int, sys.argv[1:])
for path in Path('/proc').glob('[0-9]*/stat'):
    if int(path.parent.name) in (os.getpid(), excluded):
        continue
    try:
        fields = path.read_text().rsplit(') ', 1)[1].split()
        if int(fields[2]) == group and fields[0] not in ('Z', 'X'):
            sys.exit(0)
    except (FileNotFoundError, PermissionError, ProcessLookupError):
        continue
sys.exit(1)
PY
}

serve() {
  settings "$app"
  # `serve` can also be called directly from a shell. Own a process group before
  # installing group cleanup traps so a user's terminal/desktop is never killed.
  current_group="$(ps -o pgid= -p "$$" | tr -d ' ')"
  if [[ "$current_group" != "$$" ]]; then
    exec setsid "$SELF" serve "$app"
  fi
  case "$app" in
    vue|react)
      cd "$WEB_INSTALL_DIR/${app}-demo"
      exec npm run dev -- --host "$WEB_BIND_ADDRESS" --port "$port" --strictPort
      ;;
    drawdb)
      exec python3 "$WEB_INSTALL_DIR/serve-static.py" "$WEB_INSTALL_DIR/drawdb/dist" --bind "$WEB_BIND_ADDRESS" --port "$port"
      ;;
    stirling)
      cd /opt/stirling-pdf
      mkdir -p configs logs customFiles pipeline/watchedFolders pipeline/finishedFolders storage
      export PATH="/opt/stirling-pdf/bin:/opt/stirling-pdf/venv/bin:/opt/stirling-pdf/jre/bin:$PATH"
      export SYSTEM_ENABLEANALYTICS="${SYSTEM_ENABLEANALYTICS:-false}"
      export SECURITY_ENABLELOGIN="${SECURITY_ENABLELOGIN:-false}"
      export TESS_BASE_PATH="${TESS_BASE_PATH:-/usr/share/tesseract-ocr/5/tessdata}"
      # Override upstream Docker paths; leave other desktop Python/Java intact.
      export SYSTEM_CUSTOMPATHS_OPERATIONS_WEASYPRINT=/opt/stirling-pdf/venv/bin/weasyprint
      export SYSTEM_CUSTOMPATHS_OPERATIONS_UNOCONVERT=/opt/stirling-pdf/venv/bin/unoconvert
      export SYSTEM_CUSTOMPATHS_OPERATIONS_OCRMYPDF=/opt/stirling-pdf/venv/bin/ocrmypdf
      export SYSTEM_CUSTOMPATHS_OPERATIONS_CALIBRE=/usr/bin/ebook-convert
      export SYSTEM_CUSTOMPATHS_OPERATIONS_SOFFICE=/usr/bin/soffice
      export PROCESS_EXECUTOR_SESSION_LIMIT_LIBRE_OFFICE_SESSION_LIMIT=1
      mkdir -p /opt/stirling-pdf/configs/uno-profile
      # The upstream shell entrypoint starts UNO; the plain JAR does not.
      # Keep its profile independent of the interactive LibreOffice desktop.
      /opt/stirling-pdf/venv/bin/unoserver --interface 127.0.0.1 \
        --port 2003 --uno-port 2002 \
        --user-installation /opt/stirling-pdf/configs/uno-profile \
        --conversion-timeout 120 >"$WEB_LOG_DIR/stirling-uno.log" 2>&1 &
      uno_pid=$!
      # Both children inherit this service's process group and terminate together.
      stop_stirling_children() {
        trap - EXIT
        trap '' TERM INT
        kill -TERM -- "-$$" 2>/dev/null || true
        cleanup_deadline=$((SECONDS + 8))
        while (( SECONDS < cleanup_deadline )); do
          if ! group_has_live_members "$$" "$$"; then return 0; fi
          sleep 0.2
        done
        # A child that ignores TERM must not survive a failed on-demand service.
        kill -KILL -- "-$$" 2>/dev/null || true
      }
      trap stop_stirling_children EXIT
      trap 'exit 0' TERM INT
      # Bound the Java heap independently of the rest of the desktop session.
      /opt/stirling-pdf/jre/bin/java "-Xmx${STIRLING_JAVA_MAX_HEAP:-2g}" \
        -Djava.awt.headless=true -jar /opt/stirling-pdf/Stirling-PDF.jar \
        "--server.address=$WEB_BIND_ADDRESS" "--server.port=$port" \
        --processExecutor.sessionLimit.libreOfficeSessionLimit=1 &
      java_pid=$!
      # Failure of either conversion helper or JVM makes this service fail.
      wait -n "$java_pid" "$uno_pid"
      echo 'Stirling JVM or UNO helper exited.' >&2
      return 1
      ;;
  esac
}

start_one() {
  local name="$1" pid born
  settings "$name"
  # Serialize double-clicks and concurrent start requests for this app.
  exec 9>"$WEB_STATE_DIR/$name.lock"
  flock 9
  if ! running "$name"; then
    nohup setsid "$SELF" serve "$name" >"$WEB_LOG_DIR/$name.log" 2>&1 9>&- &
    pid=$!
    born="$(process_birth "$pid")"
    printf '%s %s\n' "$pid" "$born" > "$WEB_STATE_DIR/$name.pid"
  fi
  for (( attempt=0; attempt<wait_seconds; attempt++ )); do
    if curl --fail --silent --max-time 2 "$url" >/dev/null; then
      echo "$name: $url"
      flock -u 9
      return 0
    fi
    if ! running "$name"; then
      echo "$name exited. See $WEB_LOG_DIR/$name.log" >&2
      tail -n 30 "$WEB_LOG_DIR/$name.log" >&2
      flock -u 9
      return 1
    fi
    sleep 1
  done
  echo "$name did not become ready. See $WEB_LOG_DIR/$name.log" >&2
  flock -u 9
  return 1
}

stop_one() {
  local name="$1" pid born actual stop_deadline
  if [[ ! -r "$WEB_STATE_DIR/$name.pid" ]]; then
    echo "$name: stopped"
    return 0
  fi
  read -r pid born < "$WEB_STATE_DIR/$name.pid"
  [[ "$pid" =~ ^[0-9]+$ && "$born" =~ ^[0-9]+$ ]] || { echo "Invalid PID record for $name" >&2; return 1; }
  if [[ -r "/proc/$pid/stat" ]]; then
    actual="$(process_birth "$pid" identity)"
    if [[ "$actual" != "$born" ]]; then
      echo "$name: stale PID record; process left untouched" >&2
      rm -f "$WEB_STATE_DIR/$name.pid"
      return 0
    fi
  fi
  # The group can remain after its leader exits (e.g. UNO's soffice child).
  # Linux retains the PGID identity until every member has exited.
  if group_has_live_members "$pid"; then
    kill -TERM -- "-$pid" 2>/dev/null || true
    # Use elapsed-time deadlines, including /proc probe overhead under emulation.
    stop_deadline=$((SECONDS + 8))
    while (( SECONDS < stop_deadline )); do
      if ! group_has_live_members "$pid"; then break; fi
      sleep 0.2
    done
    if group_has_live_members "$pid"; then
      kill -KILL -- "-$pid" 2>/dev/null || true
      stop_deadline=$((SECONDS + 3))
      while (( SECONDS < stop_deadline )); do
        if ! group_has_live_members "$pid"; then break; fi
        sleep 0.2
      done
    fi
    if group_has_live_members "$pid"; then
      echo "$name: process group did not terminate" >&2
      return 1
    fi
  fi
  rm -f "$WEB_STATE_DIR/$name.pid"
  echo "$name: stopped"
}

case "$action" in
  serve) serve;;
  supervise)
    [[ "$app" == all ]] || { echo 'supervise requires all' >&2; exit 2; }
    cleanup() { for name in vue react drawdb stirling; do stop_one "$name"; done; }
    trap cleanup EXIT
    trap 'exit 0' TERM INT
    for name in vue react drawdb stirling; do start_one "$name"; done
    while sleep 2; do
      for name in vue react drawdb stirling; do
        if ! running "$name"; then
          echo "$name terminated; stopping the web service group." >&2
          exit 1
        fi
      done
    done
    ;;
  open)
    [[ "$app" != all ]] || { echo 'Specify one app to open.' >&2; exit 2; }
    start_one "$app"
    exec xdg-open "$url"
    ;;
  start|stop|status)
    if [[ "$app" == all ]]; then apps=(vue react drawdb stirling); else settings "$app"; apps=("$app"); fi
    for app in "${apps[@]}"; do
      case "$action" in
        start) start_one "$app";;
        stop) stop_one "$app";;
        status) if running "$app"; then settings "$app"; echo "$app: running $url"; else echo "$app: stopped"; fi;;
      esac
    done
    ;;
  *) echo 'Usage: free-desktop-web {open|start|stop|status|serve|supervise} {vue|react|drawdb|stirling|all}' >&2; exit 2;;
esac
