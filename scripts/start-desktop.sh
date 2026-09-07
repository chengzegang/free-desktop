#!/usr/bin/env bash
# Keep the desktop services in the foreground and forward container signals.
set -Eeuo pipefail

export HOME="${HOME:-/root}"
export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/0}"
export DBUS_SESSION_BUS_ADDRESS="unix:path=${XDG_RUNTIME_DIR}/bus"
export PULSE_SERVER="unix:${XDG_RUNTIME_DIR}/pulse/native"
export XDG_CURRENT_DESKTOP=XFCE
export XDG_SESSION_DESKTOP=xfce
export DESKTOP_SESSION=xfce

readonly runtime_dir=/run/free-desktop
readonly config_dir=/usr/local/share/free-desktop

wait_for_x() {
  local attempt
  for attempt in {1..60}; do
    if timeout 2 xdpyinfo -display "$DISPLAY" >/dev/null 2>&1; then return 0; fi
    sleep 1
  done
  echo "X server did not become ready at ${DISPLAY}" >&2
  return 1
}

wait_for_bus() {
  local attempt
  for attempt in {1..60}; do
    if timeout 2 dbus-send --session --print-reply --dest=org.freedesktop.DBus \
      / org.freedesktop.DBus.ListNames >/dev/null 2>&1; then return 0; fi
    sleep 1
  done
  echo "Session D-Bus did not become ready" >&2
  return 1
}

case "${1:-desktop}" in
  xvfb)
    exec Xvfb "$DISPLAY" -screen 0 \
      "${DESKTOP_RESOLUTION:-1920x1080}x${DESKTOP_DEPTH:-24}" \
      -nolisten tcp -ac -noreset +extension RANDR
    ;;
  session-bus)
    exec dbus-daemon --session --nofork --nopidfile --address="$DBUS_SESSION_BUS_ADDRESS"
    ;;
  system-bus)
    exec dbus-daemon --system --nofork --nopidfile
    ;;
  audio)
    wait_for_bus
    # User mode is intentional even for UID 0: every desktop client is root,
    # and the private runtime directory authenticates the native socket.
    exec pulseaudio --daemonize=no --use-pid-file=no --exit-idle-time=-1 \
      --disallow-exit --log-target=stderr -nF "${config_dir}/pulse.pa"
    ;;
  session)
    wait_for_x
    wait_for_bus
    exec startxfce4
    ;;
  vnc)
    wait_for_x
    # Only noVNC can reach this unauthenticated socket from outside the
    # container. Bind published 6080 to a trusted host interface.
    exec x11vnc -display "$DISPLAY" -rfbport 5900 -listen 127.0.0.1 \
      -forever -shared -nopw -noxdamage -repeat
    ;;
  novnc)
    exec websockify --web=/usr/share/novnc 0.0.0.0:6080 127.0.0.1:5900
    ;;
  web-apps)
    # This hook is opt-in; service installation does not imply startup.
    if [[ "${ENABLE_WEB_APPS:-0}" != 1 ]]; then
      echo "Web applications are disabled; set ENABLE_WEB_APPS=1 to enable the hook."
      exec sleep infinity
    fi
    if [[ ! -x /usr/local/bin/free-desktop-web ]]; then
      echo "ENABLE_WEB_APPS=1, but free-desktop-web is missing" >&2
      exit 1
    fi
    exec /usr/local/bin/free-desktop-web supervise all
    ;;
  watchdog)
    exec python3 -u "${config_dir}/supervisor-watch.py"
    ;;
  desktop) ;;
  *)
    # Preserve the image's normal `docker run IMAGE command ...` interface.
    # Command-only runs still receive runtime mirror overrides. Internal
    # supervisor subcommands take their branches above without rewriting files.
    if [[ "$(id -u)" == 0 && -x /usr/local/bin/configure-package-sources.sh ]]; then
      /usr/local/bin/configure-package-sources.sh
    fi
    exec "$@"
    ;;
esac

if [[ "$(id -u)" != 0 ]]; then
  echo "This image's default desktop requires UID 0." >&2
  exit 1
fi
if [[ ! "$DISPLAY" =~ ^:[0-9]+$ ]] || \
   [[ ! "${DESKTOP_RESOLUTION:-1920x1080}" =~ ^[0-9]{3,5}x[0-9]{3,5}$ ]] || \
   [[ ! "${DESKTOP_DEPTH:-24}" =~ ^(16|24|32)$ ]]; then
  echo "Invalid DISPLAY, DESKTOP_RESOLUTION, or DESKTOP_DEPTH" >&2
  exit 1
fi

install -d -m 0700 "$XDG_RUNTIME_DIR" "$runtime_dir" "$XDG_RUNTIME_DIR/pulse"
install -d -m 0755 /run/dbus /workspace "$HOME/.config" "$HOME/Desktop"
install -d -m 1777 /tmp/.X11-unix
rm -f "$runtime_dir/failure" "$runtime_dir/shutdown"
if [[ -x /usr/local/bin/configure-package-sources.sh ]]; then
  /usr/local/bin/configure-package-sources.sh
fi

# A restarted container can retain an X lock. Never remove a live server's
# lock or kill an unrelated process merely because it owns the same display.
display_number="${DISPLAY#:}"
x_lock="/tmp/.X${display_number}-lock"
if timeout 2 xdpyinfo -display "$DISPLAY" >/dev/null 2>&1; then
  echo "An X server is already serving ${DISPLAY}; refusing to replace it." >&2
  exit 1
fi
if [[ -f "$x_lock" ]]; then
  old_pid="$(tr -d '[:space:]' < "$x_lock")"
  if [[ "$old_pid" =~ ^[0-9]+$ ]] && kill -0 "$old_pid" 2>/dev/null; then
    echo "A live process owns ${x_lock}; refusing to remove it." >&2
    exit 1
  fi
fi
rm -f "$x_lock" "/tmp/.X11-unix/X${display_number}" \
  "$XDG_RUNTIME_DIR/bus" /run/dbus/pid /run/dbus/system_bus_socket \
  "$runtime_dir/supervisor.sock" "$runtime_dir/supervisord.pid"

# A valid machine ID is needed by D-Bus, without baking a shared ID into all
# image instances. It persists for this particular container's lifetime.
if [[ ! -s /etc/machine-id ]]; then
  dbus-uuidgen > /etc/machine-id
fi
dbus-uuidgen --ensure=/etc/machine-id
dbus-uuidgen --ensure
if [[ ! -e "$HOME/.config/xfce4" ]]; then
  cp -a "${config_dir}/xfce4" "$HOME/.config/xfce4"
fi

supervisord -n -c /etc/supervisor/free-desktop.conf &
supervisor_pid=$!

stop_desktop() {
  local exit_code="$1"
  trap '' TERM INT HUP
  touch "$runtime_dir/shutdown"
  kill -TERM "$supervisor_pid" 2>/dev/null || true
  wait "$supervisor_pid" 2>/dev/null || true
  exit "$exit_code"
}
trap 'stop_desktop 143' TERM
trap 'stop_desktop 130' INT
trap 'stop_desktop 129' HUP

status=0
wait "$supervisor_pid" || status=$?
if [[ -s "$runtime_dir/failure" ]]; then
  cat "$runtime_dir/failure" >&2
  exit 1
fi
exit "$status"
