#!/usr/bin/env bash
# Bounded acceptance: UID, configured registries, live desktop, an editable
# office document round trip, an actual application window, and a screenshot.
set -Eeuo pipefail
export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/0}"
export DBUS_SESSION_BUS_ADDRESS="unix:path=${XDG_RUNTIME_DIR}/bus"
export PULSE_SERVER="unix:${XDG_RUNTIME_DIR}/pulse/native"

if [[ "$(id -u)" != 0 ]]; then
  echo "SMOKE_FAIL: expected UID 0" >&2
  exit 1
fi
if [[ "${HOME:-}" != /root ]]; then
  echo "SMOKE_FAIL: expected HOME=/root" >&2
  exit 1
fi
/usr/local/bin/healthcheck.sh

if ! command -v 7zz >/dev/null 2>&1 && ! command -v 7z >/dev/null 2>&1; then
  echo "SMOKE_FAIL: missing 7-Zip command (7zz or 7z)" >&2
  exit 1
fi
for tool in git zip unzip aria2c nano python3 rustc node npm ffmpeg libreoffice \
  blender gimp inkscape code spyder audacity shotcut kicad qgis grass scrot xwininfo; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "SMOKE_FAIL: missing command ${tool}" >&2
    exit 1
  fi
done

python3 - <<'PY'
from pathlib import Path
import configparser
import os
import subprocess

# Compare values without printing registry credentials if a caller uses an
# authenticated private mirror. This check does not contact package services.
apt_expected = os.environ.get("APT_MIRROR", "").rstrip("/")
apt_files = [Path("/etc/apt/sources.list"), *Path("/etc/apt/sources.list.d").glob("*")]
apt_text = "\n".join(path.read_text() for path in apt_files if path.is_file())
if apt_expected and apt_expected not in apt_text:
    raise SystemExit("SMOKE_FAIL: configured APT mirror not found")
npm_expected = os.environ.get("NPM_CONFIG_REGISTRY") or os.environ.get("NPM_REGISTRY")
npm_actual = subprocess.check_output(["npm", "config", "get", "registry"], text=True, timeout=15).strip()
if npm_expected and npm_actual.rstrip("/") != npm_expected.rstrip("/"):
    raise SystemExit("SMOKE_FAIL: npm registry mismatch")
pip_expected = os.environ.get("PIP_INDEX_URL")
pip_config = configparser.ConfigParser(interpolation=None)
pip_config.read("/etc/pip.conf")
pip_actual = pip_config.get("global", "index-url", fallback="")
if pip_expected and pip_actual.rstrip("/") != pip_expected.rstrip("/"):
    raise SystemExit("SMOKE_FAIL: pip registry mismatch")
print("SMOKE_PASS: root and package source configuration")
PY

# The Python controller owns a fresh LibreOffice profile and process group.
# Its cleanup can never terminate a user's existing office process.
python3 - "${1:-/workspace/desktop-smoke.png}" <<'PY'
from pathlib import Path
import os
import signal
import struct
import subprocess
import sys
import tempfile
import time
import zipfile


def run(arguments, timeout=45, **kwargs):
    return subprocess.run(arguments, timeout=timeout, check=True, **kwargs)


screenshot = Path(sys.argv[1]).expanduser().resolve()
screenshot.parent.mkdir(parents=True, exist_ok=True)
marker = "free-desktop Ubuntu 24.04 root desktop acceptance"
with tempfile.TemporaryDirectory(prefix="free-desktop-smoke-") as directory:
    work = Path(directory)
    source = work / "FreeDesktopSmoke.txt"
    source.write_text(marker + "\n", encoding="utf-8")
    documents = work / "documents"
    reopened = work / "reopened"
    documents.mkdir()
    reopened.mkdir()
    profile = "-env:UserInstallation=" + (work / "headless-profile").as_uri()
    run(["libreoffice", profile, "--headless", "--convert-to", "odt", "--outdir", str(documents), str(source)])
    document = documents / "FreeDesktopSmoke.odt"
    with zipfile.ZipFile(document) as archive:
        if marker not in archive.read("content.xml").decode("utf-8"):
            raise SystemExit("SMOKE_FAIL: saved ODT is missing its expected text")
    run(["libreoffice", profile, "--headless", "--convert-to", "txt:Text", "--outdir", str(reopened), str(document)])
    if marker not in (reopened / "FreeDesktopSmoke.txt").read_text(encoding="utf-8-sig"):
        raise SystemExit("SMOKE_FAIL: LibreOffice reopen changed the expected text")

    # Retain the useful round-trip artifact alongside the screenshot.
    artifact = screenshot.with_suffix(".odt")
    artifact.write_bytes(document.read_bytes())
    gui_profile = "-env:UserInstallation=" + (work / "gui-profile").as_uri()
    log_path = screenshot.with_suffix(".libreoffice.log")
    with log_path.open("wb") as logfile:
        process = subprocess.Popen(
            ["libreoffice", gui_profile, "--norestore", "--nodefault", "--writer", str(document)],
            stdout=logfile, stderr=subprocess.STDOUT, start_new_session=True,
        )
        try:
            deadline = time.monotonic() + 40
            found_window = False
            while time.monotonic() < deadline:
                windows = run(["xwininfo", "-root", "-tree"], timeout=5, stdout=subprocess.PIPE, text=True).stdout
                if '"FreeDesktopSmoke' in windows:
                    found_window = True
                    break
                if process.poll() is not None:
                    raise SystemExit("SMOKE_FAIL: LibreOffice GUI exited before creating a window")
                time.sleep(0.5)
            if not found_window:
                raise SystemExit("SMOKE_FAIL: LibreOffice GUI window was not observed")
            time.sleep(1)
            run(["scrot", "--overwrite", str(screenshot)], timeout=10)
            content = screenshot.read_bytes()
            if content[:8] != b"\x89PNG\r\n\x1a\n" or len(content) < 4096:
                raise SystemExit("SMOKE_FAIL: screenshot is not a nontrivial PNG")
            width, height = struct.unpack(">II", content[16:24])
            if width < 640 or height < 480:
                raise SystemExit("SMOKE_FAIL: screenshot dimensions are too small")
            print(f"SMOKE_PASS: LibreOffice saved and reopened ODT; observed GUI; screenshot {width}x{height}")
            print(f"SCREENSHOT={screenshot}")
            print(f"DOCUMENT={artifact}")
        finally:
            try:
                os.killpg(process.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait(timeout=5)
print("DESKTOP_SMOKE=PASS")
PY
