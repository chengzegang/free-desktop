#!/usr/bin/env bash
# Apply Chromium/Electron/QtWebEngine's root exception only to applications that need
# it. System-wide sandbox settings and Firefox's own sandbox remain unchanged.
set -Eeuo pipefail

if [[ "$(id -u)" != 0 ]]; then
  echo "configure-root-apps.sh must run as root" >&2
  exit 1
fi

install -d /usr/local/bin
make_wrapper() {
  local name="$1" binary="$2" kind="$3"
  [[ -x "$binary" ]] || return 0
  # Do not follow an existing alias symlink while writing the wrapper: that
  # could accidentally overwrite the vendor executable at its target.
  if [[ -L "/usr/local/bin/$name" ]]; then rm "/usr/local/bin/$name"; fi
  {
    printf '#!/usr/bin/env bash\nset -Eeuo pipefail\n'
    printf '# Root-only process exception for %s.\n' "$name"
    printf 'binary=%q\n' "$binary"
    printf 'if [[ "$(id -u)" == 0 ]]; then\n'
    if [[ "$kind" == qtwebengine ]]; then
      # Spyder's CLI does not accept Chromium's --no-sandbox flag. Qt's own
      # documented variable is confined to this application and its children.
      printf '  export QTWEBENGINE_DISABLE_SANDBOX=1\n'
      printf '  exec "$binary" "$@"\n'
    elif [[ "$kind" == code ]]; then
      printf '  exec "$binary" --no-sandbox --disable-dev-shm-usage --user-data-dir="${VSCODE_USER_DATA_DIR:-${HOME:-/root}/.config/Code}" "$@"\n'
    else
      printf '  exec "$binary" --no-sandbox --disable-dev-shm-usage "$@"\n'
    fi
    printf 'fi\nexec "$binary" "$@"\n'
  } > "/usr/local/bin/$name"
  chmod 0755 "/usr/local/bin/$name"
}

make_wrapper google-chrome /usr/bin/google-chrome-stable chromium
make_wrapper google-chrome-stable /usr/bin/google-chrome-stable chromium
make_wrapper microsoft-edge /usr/bin/microsoft-edge-stable chromium
make_wrapper microsoft-edge-stable /usr/bin/microsoft-edge-stable chromium
make_wrapper code /usr/bin/code code
make_wrapper drawio /usr/bin/drawio chromium
make_wrapper spyder /usr/bin/spyder qtwebengine
make_wrapper spyder3 /usr/bin/spyder3 qtwebengine

# sensible-browser executes the absolute x-www-browser alternative and can
# bypass PATH and desktop files. Route both Debian browser alternatives through
# the same root-aware launcher used by the desktop menu.
if [[ -x /usr/local/bin/google-chrome ]]; then
  for alternative in x-www-browser gnome-www-browser; do
    update-alternatives --install "/usr/bin/$alternative" "$alternative" \
      /usr/local/bin/google-chrome 250
    update-alternatives --set "$alternative" /usr/local/bin/google-chrome
  done
fi

python3 - <<'PY'
from pathlib import Path
import re

# Vendor desktop files sometimes hard-code /usr/bin, bypassing PATH. Rewrite
# only the executable token of their Exec entries, preserving URL placeholders
# and actions such as opening an incognito/private window.
applications = Path("/usr/share/applications")
replacements = {
    "google-chrome": "/usr/local/bin/google-chrome",
    "google-chrome-stable": "/usr/local/bin/google-chrome-stable",
    "microsoft-edge": "/usr/local/bin/microsoft-edge",
    "microsoft-edge-stable": "/usr/local/bin/microsoft-edge-stable",
    "code": "/usr/local/bin/code",
    "drawio": "/usr/local/bin/drawio",
    "spyder": "/usr/local/bin/spyder",
    "spyder3": "/usr/local/bin/spyder3",
}
for desktop in applications.glob("*.desktop"):
    original = desktop.read_text(encoding="utf-8")

    def replace_exec(match: re.Match[str]) -> str:
        token = match.group(2).strip('"')
        replacement = replacements.get(Path(token).name)
        if replacement and Path(replacement).is_file():
            return match.group(1) + replacement
        return match.group(0)

    updated = re.sub(r'^(Exec=)("[^"]+"|\S+)', replace_exec, original, flags=re.MULTILINE)
    if updated != original:
        desktop.write_text(updated, encoding="utf-8")
PY
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database /usr/share/applications
fi
