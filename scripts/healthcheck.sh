#!/usr/bin/env bash
# Check the live desktop, rather than merely checking that PID 1 still exists.
set -Eeuo pipefail
export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/0}"
export DBUS_SESSION_BUS_ADDRESS="unix:path=${XDG_RUNTIME_DIR}/bus"
export PULSE_SERVER="unix:${XDG_RUNTIME_DIR}/pulse/native"

[[ "$(id -u)" == 0 ]]
[[ ! -e /run/free-desktop/failure ]]
timeout 5 supervisorctl -c /etc/supervisor/free-desktop.conf status >/dev/null
timeout 5 xdpyinfo -display "$DISPLAY" >/dev/null
timeout 5 dbus-send --session --print-reply --dest=org.freedesktop.DBus \
  / org.freedesktop.DBus.ListNames >/dev/null
timeout 5 pactl info >/dev/null
python3 - <<'PY'
import socket
from urllib.request import urlopen

# Validate the actual RFB listener as well as the HTTP static-file service.
with socket.create_connection(("127.0.0.1", 5900), timeout=3) as connection:
    connection.settimeout(3)
    if not connection.recv(12).startswith(b"RFB "):
        raise SystemExit("VNC protocol banner is missing")
with urlopen("http://127.0.0.1:6080/vnc.html", timeout=5) as response:
    if response.status != 200 or b"noVNC" not in response.read(512 * 1024):
        raise SystemExit("noVNC client did not load")
PY
