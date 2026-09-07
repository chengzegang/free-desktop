#!/usr/bin/env bash
# Unity Hub and Editor downloads are public; license activation is a runtime step.
# Pinned defaults came from Unity's public APT index and Editor release API.
set -Eeuo pipefail
# Keep failures actionable without echoing download URLs or authenticated mirrors.
trap 'printf "Unity installation failed at line %s (exit %s).\n" "$LINENO" "$?" >&2' ERR
test "$(id -u)" = 0 || { echo 'Unity installation requires root.' >&2; exit 1; }
test "$(dpkg --print-architecture)" = amd64 || { echo 'Unity requires linux/amd64.' >&2; exit 1; }

UNITY_HUB_VERSION=${UNITY_HUB_VERSION:-3.21.1}
UNITY_HUB_URL=${UNITY_HUB_URL:-https://hub.unity3d.com/linux/repos/deb/pool/main/u/unity/unityhub_amd64/unityhub_3.21.1_amd64.deb}
UNITY_HUB_SHA256=${UNITY_HUB_SHA256:-fe0fe519114fa704525b144cda8344d434159c821ba74fd420848a23082dbb4a}
UNITY_EDITOR_VERSION=${UNITY_EDITOR_VERSION:-6000.3.23f1}
UNITY_EDITOR_URL=${UNITY_EDITOR_URL:-https://download.unity3d.com/download_unity/09d2ecc7fb28/LinuxEditorInstaller/Unity-6000.3.23f1.tar.xz}
UNITY_EDITOR_MD5=${UNITY_EDITOR_MD5:-063449fb3435edbfc53c28ae8f2edb56}
# Unity's API publishes MD5. This SHA-256 was independently measured from the
# complete official HTTPS download on 2026-09-07 after verifying that MD5; it is
# a repository reproducibility pin, not a vendor-published SHA-256 signature.
UNITY_EDITOR_SHA256=${UNITY_EDITOR_SHA256:-5eb162c3f56465b0d997581385a9f483ccb046d31bbdec2cb6f4bcc8b30bf378}
cache_dir=${FREE_DESKTOP_CACHE:-/var/cache/free-desktop}
editor_dir="/opt/unity/${UNITY_EDITOR_VERSION}"
[[ "$UNITY_EDITOR_VERSION" =~ ^[A-Za-z0-9][A-Za-z0-9._+-]*$ ]] || { echo 'Invalid Unity version label.' >&2; exit 2; }
for download_url in "$UNITY_HUB_URL" "$UNITY_EDITOR_URL"; do
    [[ "$download_url" == https://* && "$download_url" != *$'\n'* && "$download_url" != *$'\r'* ]] || {
        echo 'Unity download URLs must use HTTPS and contain no newlines.' >&2; exit 2;
    }
done
[[ "$UNITY_HUB_SHA256" =~ ^[a-fA-F0-9]{64}$ ]] || { echo 'Invalid Hub SHA-256.' >&2; exit 2; }
[[ "$UNITY_EDITOR_MD5" =~ ^[a-fA-F0-9]{32}$ ]] || { echo 'Invalid official Editor MD5.' >&2; exit 2; }
[[ "$UNITY_EDITOR_SHA256" =~ ^[a-fA-F0-9]{64}$ ]] || { echo 'Invalid Editor SHA-256.' >&2; exit 2; }
install -d "$cache_dir" /etc/apt/keyrings /etc/apt/sources.list.d /usr/local/bin /usr/local/share/free-desktop

download() {
    local url="$1" destination="$2"
    local partial="${destination}.part" deadline=$((SECONDS + 7200))
    local attempt remaining attempt_timeout previous_size downloaded status
    local no_progress=0 restarted_without_range=0
    # Reuse complete and partial archives when the build cache still has them;
    # failed builders need not retain that cache. The caller always verifies the
    # unchanged pinned hashes before using a complete file.
    [[ ! -s "$destination" ]] || return 0
    for ((attempt = 1; attempt <= 128; attempt++)); do
        remaining=$((deadline - SECONDS))
        if ((remaining <= 0)); then
            echo 'Unity download reached its 7200-second deadline.' >&2
            return 1
        fi
        attempt_timeout=$((remaining < 600 ? remaining : 600))
        previous_size=0
        if [[ -f "$partial" ]]; then previous_size=$(wc -c < "$partial"); fi
        # curl's ordinary --retry does not cover truncated responses (exit 18).
        # Every failed transfer instead resumes from the bytes already written.
        if curl --fail --silent --show-error --location --continue-at - \
            --connect-timeout 30 --speed-limit 1024 --speed-time 60 \
            --max-time "$attempt_timeout" --output "$partial" "$url"; then
            mv "$partial" "$destination"
            return 0
        else
            status=$?
        fi
        # A server which ignores Range gets exactly one clean restart. Further
        # failures remain bounded and preserve the partial download for diagnosis.
        if ((status == 33 && restarted_without_range == 0)); then
            rm -f "$partial"
            restarted_without_range=1
        fi
        downloaded=0
        if [[ -f "$partial" ]]; then downloaded=$(wc -c < "$partial"); fi
        if ((downloaded > previous_size)); then
            no_progress=0
        else
            no_progress=$((no_progress + 1))
        fi
        printf 'Unity download attempt %s/128 retained %s bytes (curl exit %s).\n' \
            "$attempt" "$downloaded" "$status" >&2
        if ((no_progress >= 6)); then
            echo 'Unity download made no byte progress in six attempts.' >&2
            return 1
        fi
        remaining=$((deadline - SECONDS))
        if ((attempt < 128 && remaining > 0)); then
            sleep "$((remaining < 2 ? remaining : 2))"
        fi
    done
    echo 'Unity download failed after 128 attempts.' >&2
    return 1
}

# Install the official scoped signing key for future Hub apt updates. No global
# trusted keyring or unsigned apt repository is introduced.
curl --fail --silent --show-error --location --retry 3 --connect-timeout 30 --max-time 180 \
    https://hub.unity3d.com/linux/keys/public -o "$cache_dir/unityhub-public.asc"
gpg --batch --yes --dearmor -o /etc/apt/keyrings/unityhub.gpg "$cache_dir/unityhub-public.asc"
chmod 0644 /etc/apt/keyrings/unityhub.gpg
cat > /etc/apt/sources.list.d/unityhub.sources <<'EOF'
Types: deb
URIs: https://hub.unity3d.com/linux/repos/deb
Suites: stable
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/unityhub.gpg
EOF

hub_archive="$cache_dir/unityhub_${UNITY_HUB_VERSION}_amd64.deb"
download "$UNITY_HUB_URL" "$hub_archive"
printf '%s  %s\n' "$UNITY_HUB_SHA256" "$hub_archive" | sha256sum --check --strict -
[[ "$(dpkg-deb --field "$hub_archive" Package)" == unityhub ]]
[[ "$(dpkg-deb --field "$hub_archive" Version)" == "$UNITY_HUB_VERSION" ]]
apt-get update
# Keep Hub's verified local archive authoritative even if the vendor repository
# publishes another file under the same version. Later user updates still see it.
test -s /etc/apt/sources.list.d/ubuntu.sources
DEBIAN_FRONTEND=noninteractive apt-get \
    -o Dir::Etc::sourcelist=/etc/apt/sources.list.d/ubuntu.sources \
    -o Dir::Etc::sourceparts=- \
    install -y --no-install-recommends --no-remove \
    "$hub_archive" libgtk2.0-0t64 libglu1-mesa libncurses6 libnss3 libnspr4 \
    libxss1 libxtst6 libasound2t64 libvulkan1
# Current official DEBs ship /usr/bin/unityhub as a relative symlink into
# /usr/lib/unityhub. Check that vendor launcher before the large Editor install.
test -x /usr/bin/unityhub

editor_archive="$cache_dir/Unity-${UNITY_EDITOR_VERSION}.tar.xz"
download "$UNITY_EDITOR_URL" "$editor_archive"
printf '%s  %s\n' "$UNITY_EDITOR_MD5" "$editor_archive" | md5sum --check --strict -
printf '%s  %s\n' "$UNITY_EDITOR_SHA256" "$editor_archive" | sha256sum --check --strict -
observed_editor_sha256=$(sha256sum "$editor_archive" | cut -d ' ' -f 1)
install -d "$editor_dir"
# The downloaded archive is a complete Editor bundle; optional platform SDKs are
# not selected implicitly. Python's data filter retains only safe archive types.
/usr/bin/python3 - "$editor_archive" "$editor_dir" <<'PY'
import sys
import tarfile
with tarfile.open(sys.argv[1], "r:xz") as archive:
    archive.extractall(sys.argv[2], filter="data")
PY
test -x "$editor_dir/Editor/Unity"
ln -sfn "$editor_dir" /opt/unity/current
cat > /usr/local/bin/unity-editor <<'EOF'
#!/usr/bin/env bash
# Activation is deliberately left to the user's Unity account at runtime.
set -euo pipefail
exec /opt/unity/current/Editor/Unity "$@"
EOF
cat > /usr/local/bin/unityhub <<'EOF'
#!/usr/bin/env bash
# Hub uses Chromium; root needs a per-process exception, not a global policy.
set -euo pipefail
if [[ "$(id -u)" == 0 ]]; then
    exec /usr/bin/unityhub --no-sandbox --disable-dev-shm-usage "$@"
fi
exec /usr/bin/unityhub "$@"
EOF
chmod 0755 /usr/local/bin/unity-editor /usr/local/bin/unityhub
test -x /usr/bin/unityhub

# Vendor desktop files may bypass PATH, so route their executable through the
# root-aware wrapper while preserving their existing arguments and URI handling.
/usr/bin/python3 - <<'PY'
from pathlib import Path
import re
for desktop in Path("/usr/share/applications").glob("*unityhub*.desktop"):
    contents = desktop.read_text()
    contents = re.sub(r'^Exec=(?:"[^"]*unityhub"|\S*unityhub)(?=\s|$)',
                      'Exec=/usr/local/bin/unityhub', contents, flags=re.MULTILINE)
    desktop.write_text(contents)
PY
cat > /usr/share/applications/unity-editor.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Unity Editor
Comment=Unity 6.3 LTS; activate with your own account at runtime
Exec=/usr/local/bin/unity-editor
Terminal=false
Categories=Development;IDE;
EOF

# Do not record credentials or claim that file installation activated a license.
/usr/bin/python3 - "$UNITY_HUB_VERSION" "$UNITY_EDITOR_VERSION" "$UNITY_HUB_SHA256" \
    "$UNITY_EDITOR_MD5" "$observed_editor_sha256" "$UNITY_EDITOR_SHA256" <<'PY'
import json
import sys
from pathlib import Path
Path("/usr/local/share/free-desktop/unity-installation.json").write_text(json.dumps({
    "unity_hub_version": sys.argv[1], "unity_editor_version": sys.argv[2],
    "hub_sha256": sys.argv[3], "editor_vendor_md5": sys.argv[4],
    "editor_observed_sha256": sys.argv[5], "editor_pinned_sha256_verified": bool(sys.argv[6]),
    "installation_source": "public_official_downloads",
    "license_activated": False, "editor_gui_validated": False,
    "optional_platform_modules_installed": False,
}, indent=2) + "\n")
PY
printf 'Unity Hub %s and Editor %s installed; activation remains a runtime step.\n' \
    "$UNITY_HUB_VERSION" "$UNITY_EDITOR_VERSION"
