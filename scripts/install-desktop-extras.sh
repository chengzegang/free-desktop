#!/usr/bin/env bash
# Install the reviewed amd64 vendor packages and standalone desktop applications.
# A failed download, hash check, extraction, or package installation aborts the build.
set -Eeuo pipefail

stage="${1:-all}"
case "$stage" in vendor|extras|all|validate|prefetch) ;; *) echo "Usage: $0 {vendor|extras|all|validate|prefetch}" >&2; exit 2 ;; esac
script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
manifest="${DESKTOP_ASSET_MANIFEST:-$script_dir/../config/desktop-assets.json}"
asset_cache="${DESKTOP_ASSET_CACHE:-/var/cache/free-desktop/assets}"
apps_dir=/opt/free-desktop/apps

# Validate the lock before reading fields into shell commands. Download mirrors may
# change only the transport URL; the reviewed checksum is always enforced.
python3 - "$manifest" <<'PY'
import json, re, sys
from urllib.parse import urlsplit
lock = json.load(open(sys.argv[1]))
assert lock['schema_version'] == 1 and lock['architecture'] == 'amd64'
ids = set()
for asset in lock['assets']:
    assert re.fullmatch(r'[a-z][a-z0-9-]*', asset['id']) and asset['id'] not in ids
    ids.add(asset['id'])
    assert asset['stage'] in ('vendor', 'extras')
    assert asset['kind'] in ('key', 'deb', 'zip', 'tar', 'appimage', 'photogimp')
    assert urlsplit(asset['url']).scheme == 'https'
    assert re.fullmatch(r'[A-Za-z0-9._+~-]+', asset['filename'])
    algorithm = 'sha256' if 'sha256' in asset else 'sha512'
    assert re.fullmatch(r'[0-9a-f]{64}' if algorithm == 'sha256' else r'[0-9a-f]{128}', asset[algorithm])
    assert asset['version'] and '\n' not in asset['version']
    if asset['kind'] in ('zip', 'tar', 'appimage'):
        assert re.fullmatch(r'[a-z][a-z0-9-]*', asset['directory'])
        for field in ('binary', 'archive_root'):
            value = asset.get(field, '.')
            assert not value.startswith('/') and '..' not in value.split('/')
            assert re.fullmatch(r'[A-Za-z0-9._/+~-]+', value)
print(f"Validated {len(ids)} desktop asset locks")
PY
[[ "$stage" != validate ]] || exit 0
if [[ "$stage" != prefetch ]]; then
    [[ "$(id -u)" == 0 && "$(dpkg --print-architecture)" == amd64 ]] || {
        echo 'This installer requires root on linux/amd64.' >&2; exit 1;
    }
fi
mkdir -p "$asset_cache"

fetch_stage() {
    # Python performs URL construction and checksum streaming; curl supplies the
    # system CA trust store and honours the build's standard HTTPS proxy settings.
    python3 - "$manifest" "$asset_cache" "$1" <<'PY'
import hashlib, json, os, pathlib, re, subprocess, sys, time
from urllib.parse import urlsplit
lock = json.load(open(sys.argv[1]))
cache, wanted = pathlib.Path(sys.argv[2]), sys.argv[3]
base = os.environ.get('DESKTOP_ASSET_BASE_URL', '').rstrip('/')
if base and urlsplit(base).scheme not in ('https', 'http', 'file'):
    raise SystemExit('DESKTOP_ASSET_BASE_URL must be an HTTPS/HTTP/file URL')
def checksum(path, algorithm):
    result = hashlib.new(algorithm)
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(4 * 1024 * 1024), b''):
            result.update(chunk)
    return result.hexdigest()
for asset in lock['assets']:
    if wanted != 'all' and asset['stage'] != wanted:
        continue
    destination = cache / asset['filename']
    algorithm = 'sha256' if 'sha256' in asset else 'sha512'
    expected = asset[algorithm]
    if destination.exists() and checksum(destination, algorithm) == expected:
        print(f"Cached and verified: {asset['id']} {asset['version']}", flush=True)
        continue
    url = base + '/' + asset['filename'] if base else asset['url']
    if not base and asset.get('download_method') == 'wps-public-page':
        # WPS's public download page calculates a short-lived CDN URL in its
        # JavaScript. Read that public value at build time; never retain a signed
        # URL or substitute a newer package for the version in this lock.
        page = subprocess.check_output([
            'curl', '--fail', '--silent', '--show-error', '--location',
            '--connect-timeout', '30', '--max-time', '120',
            'https://www.wps.cn/product/wpslinux/'
        ], text=True)
        match = re.search(r'var\s+secrityKey\s*=\s*"([^"\r\n]+)"', page)
        if not match:
            raise SystemExit('WPS public download page changed; refresh the installer or use a checksum-verified asset mirror')
        timestamp = str(int(time.time()))
        signature = hashlib.md5((match.group(1) + urlsplit(url).path + timestamp).encode()).hexdigest()
        url += '?t=' + timestamp + '&k=' + signature
    temporary = destination.with_name(destination.name + '.partial')
    print(f"Downloading: {asset['id']} {asset['version']}", flush=True)
    # Resume interrupted large archives instead of discarding every completed
    # byte on a proxy disconnect. The immutable checksum is the completion test.
    deadline = time.monotonic() + int(os.environ.get('DESKTOP_DOWNLOAD_TIMEOUT', '3600'))
    restarted_without_range = False
    no_progress = 0
    for attempt in range(64):
        if temporary.exists() and checksum(temporary, algorithm) == expected:
            break
        remaining = int(deadline - time.monotonic())
        if remaining <= 0:
            raise SystemExit(f"Download deadline reached: {asset['id']}")
        previous_size = temporary.stat().st_size if temporary.exists() else 0
        transfer = subprocess.run([
            'curl', '--fail', '--silent', '--show-error', '--location',
            '--continue-at', '-', '--connect-timeout', '30',
            '--speed-limit', '1024', '--speed-time', '60',
            '--max-time', str(min(600, remaining)),
            '--output', str(temporary), url
        ])
        if transfer.returncode == 0:
            break
        # Servers which do not implement byte ranges get one clean restart.
        if transfer.returncode == 33 and not restarted_without_range:
            temporary.unlink(missing_ok=True)
            restarted_without_range = True
        downloaded = temporary.stat().st_size if temporary.exists() else 0
        no_progress = 0 if downloaded > previous_size else no_progress + 1
        print(f"Retry {attempt + 1}/64: {asset['id']} retained {downloaded} bytes (curl exit {transfer.returncode})", flush=True)
        if no_progress >= 6:
            raise SystemExit(f"Download made no progress in six attempts: {asset['id']}")
        time.sleep(2)
    else:
        raise SystemExit(f"Download failed after 64 attempts: {asset['id']}")
    if checksum(temporary, algorithm) != expected:
        temporary.unlink()
        raise SystemExit(f"Checksum mismatch: {asset['id']}; refusing to install")
    temporary.replace(destination)
    print(f"Verified: {asset['id']} {algorithm}={expected}", flush=True)
PY
}

asset_file() {
    python3 - "$manifest" "$asset_cache" "$1" <<'PY'
import json, pathlib, sys
asset = next(a for a in json.load(open(sys.argv[1]))['assets'] if a['id'] == sys.argv[3])
print(pathlib.Path(sys.argv[2]) / asset['filename'])
PY
}

configure_vendor_repositories() {
    local google_key microsoft_key mozilla_key
    google_key="$(asset_file google-key)"
    microsoft_key="$(asset_file microsoft-key)"
    mozilla_key="$(asset_file mozilla-key)"
    install -d -m 0755 /etc/apt/keyrings
    gpg --batch --yes --dearmor -o /etc/apt/keyrings/free-desktop-google.gpg "$google_key"
    gpg --batch --yes --dearmor -o /etc/apt/keyrings/free-desktop-microsoft.gpg "$microsoft_key"
    install -m 0644 "$mozilla_key" /etc/apt/keyrings/free-desktop-mozilla.asc
    cat > /etc/apt/sources.list.d/google-chrome.list <<EOF
deb [arch=amd64 signed-by=/etc/apt/keyrings/free-desktop-google.gpg] ${CHROME_APT_URI:-https://dl.google.com/linux/chrome/deb} stable main
EOF
    cat > /etc/apt/sources.list.d/microsoft-edge.list <<EOF
deb [arch=amd64 signed-by=/etc/apt/keyrings/free-desktop-microsoft.gpg] ${MICROSOFT_APT_URI:-https://packages.microsoft.com}/repos/edge stable main
EOF
    cat > /etc/apt/sources.list.d/vscode.sources <<EOF
Types: deb
URIs: ${MICROSOFT_APT_URI:-https://packages.microsoft.com}/repos/code
Suites: stable
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/free-desktop-microsoft.gpg
EOF
    cat > /etc/apt/sources.list.d/mozilla.list <<EOF
deb [arch=amd64 signed-by=/etc/apt/keyrings/free-desktop-mozilla.asc] ${FIREFOX_APT_URI:-https://packages.mozilla.org/apt} mozilla main
EOF
    cat > /etc/apt/preferences.d/free-desktop-firefox <<'EOF'
Package: firefox*
Pin: release o=Ubuntu
Pin-Priority: -1

Package: firefox*
Pin: origin packages.mozilla.org
Pin-Priority: 1000
EOF
    # Stop the VS Code postinst prompt from adding a duplicate repository.
    printf '%s\n' 'code code/add-microsoft-repo boolean false' | debconf-set-selections
}

install_debs() {
    local current_stage="$1"
    local -a debs=()
    while IFS= read -r deb; do debs+=("$deb"); done < <(
        python3 - "$manifest" "$asset_cache" "$current_stage" <<'PY'
import json, pathlib, sys
for asset in json.load(open(sys.argv[1]))['assets']:
    if asset['stage'] == sys.argv[3] and asset['kind'] == 'deb':
        print(pathlib.Path(sys.argv[2]) / asset['filename'])
PY
    )
    if (( ${#debs[@]} )); then
        # APT may prefer a repository's same-version DEB over an explicit local
        # path. Resolve only Ubuntu dependencies during this install so the
        # SHA-verified local archives are used; vendor update sources stay intact.
        test -s /etc/apt/sources.list.d/ubuntu.sources
        DEBIAN_FRONTEND=noninteractive apt-get \
            -o Dir::Etc::sourcelist=/etc/apt/sources.list.d/ubuntu.sources \
            -o Dir::Etc::sourceparts=- \
            install -y --no-install-recommends --no-remove "${debs[@]}"
    fi
}

make_launcher() {
    local name="$1" executable="$2"
    [[ -x "$executable" ]] || { echo "Missing executable: $executable" >&2; exit 1; }
    # Wrappers use the real installation path so AppRun and relative resources
    # resolve correctly even when launched through /usr/local/bin.
    cat > "/usr/local/bin/$name" <<EOF
#!/usr/bin/env bash
set -e
exec "$executable" "\$@"
EOF
    chmod 0755 "/usr/local/bin/$name"
}

make_desktop_entry() {
    local command="$1" title="$2" categories="$3" icon="$4"
    cat > "/usr/share/applications/free-desktop-$command.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$title
Exec=/usr/local/bin/$command %F
Icon=$icon
Terminal=false
Categories=$categories
EOF
}

install_archives() {
    local rows work id kind filename directory binary root
    work="$(mktemp -d /tmp/free-desktop-extract.XXXXXX)"
    rows="$work/assets.tsv"
    python3 - "$manifest" > "$rows" <<'PY'
import json, sys
for asset in json.load(open(sys.argv[1]))['assets']:
    if asset['stage'] == 'extras' and asset['kind'] not in ('key', 'deb', 'photogimp'):
        print('\t'.join(str(asset.get(k, '-')) for k in ('id', 'kind', 'filename', 'directory', 'binary', 'archive_root')))
PY
    mkdir -p "$apps_dir" /usr/local/bin /usr/share/applications
    while IFS=$'\t' read -r id kind filename directory binary root; do
        mkdir -p "$work/$id" "$apps_dir/$directory"
        case "$kind" in
            appimage)
                # Modern type-2 runtimes may be static PIE executables that an
                # amd64 emulator cannot execute. Extract their SquashFS payload
                # directly; no AppImage runtime, FUSE, or privileged mount runs.
                python3 "$script_dir/extract-appimage.py" \
                    "$asset_cache/$filename" "$work/$id/squashfs-root"
                cp -a "$work/$id/squashfs-root/." "$apps_dir/$directory/"
                ;;
            tar)
                tar -xf "$asset_cache/$filename" -C "$apps_dir/$directory" --strip-components=1
                ;;
            zip)
                unzip -q "$asset_cache/$filename" -d "$work/$id/unpacked"
                if [[ "$root" == '-' ]]; then root=.; fi
                cp -a "$work/$id/unpacked/$root/." "$apps_dir/$directory/"
                ;;
            *) echo "Unsupported archive type: $kind" >&2; exit 1 ;;
        esac
        chmod a+x "$apps_dir/$directory/$binary"
        make_launcher "$id" "$apps_dir/$directory/$binary"
        rm -rf -- "$work/$id"
    done < "$rows"
    make_launcher librepcb-cli "$apps_dir/librepcb/bin/librepcb-cli"
    make_launcher Slicer "$apps_dir/slicer/Slicer"
    make_launcher ImageJ-linux64 "$apps_dir/fiji/ImageJ-linux64"
    make_desktop_entry godot 'Godot Engine' 'Development;IDE;' applications-development
    make_desktop_entry freecad 'FreeCAD' 'Graphics;Engineering;' applications-engineering
    make_desktop_entry librepcb 'LibrePCB' 'Development;Electronics;' applications-engineering
    make_desktop_entry zotero 'Zotero' 'Office;Education;' applications-office
    make_desktop_entry slicer '3D Slicer' 'Graphics;Science;MedicalSoftware;' applications-science
    make_desktop_entry fiji 'Fiji (ImageJ)' 'Graphics;Science;' applications-science
    rm -rf -- "$work"
}

install_photogimp() {
    local work photogimp_archive target
    work="$(mktemp -d /tmp/free-desktop-photogimp.XXXXXX)"
    photogimp_archive="$(asset_file photogimp)"
    unzip -q "$photogimp_archive" -d "$work"
    [[ -f "$work/PhotoGIMP-linux/.config/GIMP/3.0/gimprc" ]]
    # GIMP 3.2 continues to use its 3.0 configuration directory. Seed both the
    # default root home and /etc/skel for explicitly created additional users.
    for target in /root /etc/skel; do
        mkdir -p "$target/.config/GIMP/3.0" "$target/.local/share"
        cp -a "$work/PhotoGIMP-linux/.config/GIMP/3.0/." "$target/.config/GIMP/3.0/"
        cp -a "$work/PhotoGIMP-linux/.local/share/." "$target/.local/share/"
        # The upstream patch ships a Flatpak-only launcher; this image uses the
        # native extracted AppImage and must rewrite that launcher explicitly.
        sed -i 's|^Exec=.*|Exec=/usr/local/bin/gimp %U|' "$target/.local/share/applications/org.gimp.GIMP.desktop"
    done
    make_launcher photogimp "$apps_dir/gimp/AppRun"
    cp /root/.local/share/applications/org.gimp.GIMP.desktop /usr/share/applications/org.gimp.GIMP.desktop
    rm -rf -- "$work"
}

if [[ "$stage" == prefetch ]]; then fetch_stage all; exit 0; fi
if [[ "$stage" == vendor || "$stage" == all ]]; then
    fetch_stage vendor
    configure_vendor_repositories
    apt-get update
    install_debs vendor
    # Browser postinst scripts may recreate their source file; restore the
    # configured mirrors and explicit keyrings after installation.
    configure_vendor_repositories
fi
if [[ "$stage" == extras || "$stage" == all ]]; then
    # Check WPS's undeclared postinst tools and the AppImage extraction tool
    # before downloading/extracting. Missing dependencies must be reported
    # before dpkg can enter a half-configured state.
    for prerequisite in hexdump readelf unsquashfs; do
        command -v "$prerequisite" >/dev/null || {
            echo "Desktop installation prerequisite missing: $prerequisite (install bsdextrautils, binutils, and squashfs-tools)" >&2
            exit 1
        }
    done
    [[ -f "$script_dir/extract-appimage.py" ]] || { echo 'AppImage extraction helper is missing' >&2; exit 1; }
    fetch_stage extras
    apt-get update
    install_debs extras
    install_archives
    install_photogimp
fi
install -d /opt/free-desktop/install-manifests
install -m 0644 "$manifest" "/opt/free-desktop/install-manifests/desktop-$stage.json"
