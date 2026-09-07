#!/usr/bin/env bash
# Install public web applications at image build time; never download at launch.
set -Eeuo pipefail

WEB_SOURCE_DIR="${WEB_SOURCE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../web" && pwd)}"
WEB_INSTALL_DIR="${WEB_INSTALL_DIR:-/opt/free-desktop/web-apps}"
NPM_CONFIG_REGISTRY="${NPM_CONFIG_REGISTRY:-${NPM_REGISTRY:-https://mirrors.huaweicloud.com/repository/npm/}}"
PIP_INDEX_URL="${PIP_INDEX_URL:-https://repo.huaweicloud.com/repository/pypi/simple/}"
export NPM_CONFIG_REGISTRY PIP_INDEX_URL
export npm_config_fetch_retries="${npm_config_fetch_retries:-5}"
export npm_config_fetch_retry_mintimeout="${npm_config_fetch_retry_mintimeout:-2000}"
export npm_config_fetch_retry_maxtimeout="${npm_config_fetch_retry_maxtimeout:-15000}"

# Version and checksum overrides must be changed together for a newer release.
DRAWDB_COMMIT="${DRAWDB_COMMIT:-95cc92ec0f35d30ad2d18eb8480b7ae6df780df8}"
DRAWDB_URL="${DRAWDB_URL:-https://codeload.github.com/drawdb-io/drawdb/tar.gz/${DRAWDB_COMMIT}}"
DRAWDB_SHA256="${DRAWDB_SHA256:-a80fccb3c07400f53fdd1f2ca4ef4fd29f241e51d4aabd62a5745834e3f9e0e0}"
STIRLING_VERSION="${STIRLING_VERSION:-2.14.3}"
STIRLING_URL="${STIRLING_URL:-https://github.com/Stirling-Tools/Stirling-PDF/releases/download/v${STIRLING_VERSION}/Stirling-PDF.jar}"
STIRLING_SHA256="${STIRLING_SHA256:-a909e2f92726f6c1557290ddd34fa2585b7b1c4571bd635a4ffdbb9e71f369d4}"
STIRLING_JRE_URL="${STIRLING_JRE_URL:-https://github.com/adoptium/temurin25-binaries/releases/download/jdk-25.0.4.1%2B1/OpenJDK25U-jre_x64_linux_hotspot_25.0.4.1_1.tar.gz}"
STIRLING_JRE_SHA256="${STIRLING_JRE_SHA256:-1731a34baadec5479258ea0202e4d5d865d2efeee60cb0c7d7eb056fe96ca219}"
STIRLING_IMAGEMAGICK_URL="${STIRLING_IMAGEMAGICK_URL:-https://github.com/ImageMagick/ImageMagick/releases/download/7.1.2-31/ImageMagick-7.1.2-31-gcc-x86_64.AppImage}"
STIRLING_IMAGEMAGICK_SHA256="${STIRLING_IMAGEMAGICK_SHA256:-b22dee096a68e7eb6771a6f98c16490ea78d399ffa27f34ca2ec4f02e707fd9c}"

[[ "$(id -u)" == 0 ]] || { echo "Run the installer as root inside the image." >&2; exit 1; }
[[ "$(dpkg --print-architecture)" == amd64 ]] || { echo "The pinned Stirling JRE is amd64." >&2; exit 1; }
node -e 'const [a,b]=process.versions.node.split(".").map(Number); if(a<22 || (a===22 && b<12)) process.exit(1)'
for command in curl python3 npm tar unzip unsquashfs tesseract gs qpdf pdftoppm libreoffice ebook-convert; do
  command -v "$command" >/dev/null || { echo "Missing prerequisite: $command" >&2; exit 1; }
done
mkdir -p "$WEB_INSTALL_DIR" /opt/stirling-pdf /usr/local/bin /usr/share/applications
task_tmp="$(mktemp -d /tmp/free-desktop-web-install.XXXXXX)"
trap 'rm -rf "$task_tmp"' EXIT
WEB_ASSET_CACHE_DIR="${WEB_ASSET_CACHE_DIR:-$task_tmp/download-cache}"
mkdir -p "$WEB_ASSET_CACHE_DIR"

download_checked() {
  local url="$1" checksum="$2" destination="$3"
  local cached="$WEB_ASSET_CACHE_DIR/$checksum" staging="$task_tmp/download-$checksum"
  if [[ -f "$cached" ]] && printf '%s  %s\n' "$checksum" "$cached" | sha256sum --check --strict - >/dev/null 2>&1; then
    echo "Using verified cached asset SHA256=$checksum"
  else
    curl --fail --location --silent --show-error --retry 4 --connect-timeout 30 --max-time 1800 "$url" -o "$staging"
    printf '%s  %s\n' "$checksum" "$staging" | sha256sum --check --strict -
    mv "$staging" "$cached"
  fi
  cp "$cached" "$destination"
}

use_selected_registry() {
  # A lockfile may record an absolute old mirror. Rewrite only package tarball
  # origins, retaining exact versions and integrity hashes for npm ci.
  python3 - "$1/package-lock.json" "$NPM_CONFIG_REGISTRY" <<'PY'
import json
import sys
from pathlib import Path

path, registry = Path(sys.argv[1]), sys.argv[2].rstrip('/') + '/'
data = json.loads(path.read_text())
origins = ('https://registry.npmjs.org/',
           'https://repo.huaweicloud.com/repository/npm/',
           'https://mirrors.huaweicloud.com/repository/npm/')
for package in data.get('packages', {}).values():
    resolved = package.get('resolved', '')
    for origin in origins:
        if resolved.startswith(origin):
            package['resolved'] = registry + resolved[len(origin):]
            break
path.write_text(json.dumps(data, indent=2) + '\n')
PY
}

# Source, installed dependencies and dist are retained so npm run dev/build
# work without a network connection after the image has been built.
for framework in vue react; do
  project="$WEB_INSTALL_DIR/${framework}-demo"
  mkdir -p "$project"
  cp -a "$WEB_SOURCE_DIR/${framework}-demo/." "$project/"
  use_selected_registry "$project"
  (cd "$project" && npm ci --no-audit --no-fund && npm run build)
  test -s "$project/dist/index.html"
done

# Install drawDB's own fixed source and lockfile, then localize browser assets.
download_checked "$DRAWDB_URL" "$DRAWDB_SHA256" "$task_tmp/drawdb.tar.gz"
mkdir -p "$WEB_INSTALL_DIR/drawdb"
tar -xzf "$task_tmp/drawdb.tar.gz" --strip-components=1 -C "$WEB_INSTALL_DIR/drawdb"
use_selected_registry "$WEB_INSTALL_DIR/drawdb"
(cd "$WEB_INSTALL_DIR/drawdb" && npm ci --no-audit --no-fund)
mkdir -p "$task_tmp/drawdb-assets"
cp "$WEB_SOURCE_DIR/drawdb/package.json" "$WEB_SOURCE_DIR/drawdb/package-lock.json" "$task_tmp/drawdb-assets/"
use_selected_registry "$task_tmp/drawdb-assets"
(cd "$task_tmp/drawdb-assets" && npm ci --no-audit --no-fund)
python3 "$WEB_SOURCE_DIR/drawdb/prepare-local.py" "$WEB_INSTALL_DIR/drawdb" "$task_tmp/drawdb-assets"
(cd "$WEB_INSTALL_DIR/drawdb" && npm run build)
test -s "$WEB_INSTALL_DIR/drawdb/dist/index.html"
test -s "$WEB_INSTALL_DIR/drawdb/dist/vendor/monaco/vs/loader.js"
# Retain corresponding source and the patch for the AGPL source-download link.
cp "$WEB_SOURCE_DIR/drawdb/prepare-local.py" "$WEB_INSTALL_DIR/drawdb/FREE-DESKTOP-PATCH.py"
tar --exclude='./node_modules' --exclude='./dist' --exclude='./.git' \
  -czf "$task_tmp/drawdb-source.tar.gz" -C "$WEB_INSTALL_DIR/drawdb" .
cp "$task_tmp/drawdb-source.tar.gz" "$WEB_INSTALL_DIR/drawdb/dist/free-desktop-source.tar.gz"
printf '%s\n' "$DRAWDB_COMMIT" > "$WEB_INSTALL_DIR/drawdb/UPSTREAM_COMMIT"

# The official non-login JAR is the core build with the browser UI embedded.
download_checked "$STIRLING_URL" "$STIRLING_SHA256" /opt/stirling-pdf/Stirling-PDF.jar
download_checked "$STIRLING_JRE_URL" "$STIRLING_JRE_SHA256" "$task_tmp/jre.tar.gz"
mkdir -p /opt/stirling-pdf/jre
tar -xzf "$task_tmp/jre.tar.gz" --strip-components=1 -C /opt/stirling-pdf/jre
/opt/stirling-pdf/jre/bin/java -version
# Stirling invokes ImageMagick 7's `magick`; Ubuntu Noble provides version 6.
# Read its SquashFS directly: no FUSE or execution of the AppImage ELF launcher.
download_checked "$STIRLING_IMAGEMAGICK_URL" "$STIRLING_IMAGEMAGICK_SHA256" "$task_tmp/ImageMagick.AppImage"
python3 "$(dirname "${BASH_SOURCE[0]}")/extract-appimage.py" \
  "$task_tmp/ImageMagick.AppImage" /opt/stirling-pdf/imagemagick
mkdir -p /opt/stirling-pdf/bin
cat > /opt/stirling-pdf/bin/magick <<'EOF'
#!/usr/bin/env bash
# Use the extracted official ImageMagick runtime and its bundled libraries.
exec /opt/stirling-pdf/imagemagick/AppRun "$@"
EOF
chmod +x /opt/stirling-pdf/bin/magick
/opt/stirling-pdf/bin/magick -version
python3 - /opt/stirling-pdf/Stirling-PDF.jar <<'PY'
import sys
import zipfile

with zipfile.ZipFile(sys.argv[1]) as jar:
    names = jar.namelist()
    assert any(name.endswith('/static/index.html') for name in names), 'Browser UI missing'
    assert not any(name.startswith('BOOT-INF/lib/proprietary-') for name in names), 'Unexpected proprietary module'
    assert not any(name.startswith('BOOT-INF/lib/saas-') for name in names), 'Unexpected SaaS module'
    assert jar.testzip() is None, 'Corrupt JAR entry'
PY
# Keep modern OCR dependencies independent of Spyder/QGIS's apt Python packages.
# Bridge only Ubuntu's UNO modules and native directory, not all site-packages.
python3 -m venv /opt/stirling-pdf/venv
python3 - /opt/stirling-pdf/venv <<'PY'
import importlib.util
from pathlib import Path
import subprocess
import sys
import uno  # Ubuntu's bootstrap discovers its matching native UNO directory.

site = Path(subprocess.check_output(
    [sys.argv[1] + '/bin/python', '-c', 'import sysconfig; print(sysconfig.get_paths()["purelib"])'],
    text=True).strip())
for module in ('uno', 'unohelper'):
    spec = importlib.util.find_spec(module)
    assert spec and spec.origin, f'Ubuntu python3-uno module missing: {module}'
    source = Path(spec.origin).resolve(strict=True)
    target = site / Path(spec.origin).name
    target.symlink_to(source)
# pyuno.so locates libpyuno.so relative to itself. Do not relocate/symlink it
# into site-packages: retain the LibreOffice directory for native library lookup.
native = importlib.util.find_spec('pyuno')
assert native and native.origin, 'Ubuntu UNO native module was not initialized'
(site / 'free-desktop-uno.pth').write_text(str(Path(native.origin).parent) + '\n')
PY
/opt/stirling-pdf/venv/bin/python -m pip install --no-cache-dir --prefer-binary -r "$WEB_SOURCE_DIR/stirling/requirements.txt"
/opt/stirling-pdf/venv/bin/python -m pip check
/opt/stirling-pdf/venv/bin/python -c 'import uno, cv2, ocrmypdf, weasyprint, pdf2image, cryptography; print("Stirling Python dependencies import successfully")'
/opt/stirling-pdf/venv/bin/python -m pip freeze > /opt/stirling-pdf/installed-python.txt
printf '%s\n' "$STIRLING_VERSION" > /opt/stirling-pdf/VERSION
# Verify the versioned upstream license before copying its original bytes. This
# small source artifact avoids another network dependency at the end of a build.
python3 - "$WEB_SOURCE_DIR/stirling" "$STIRLING_VERSION" <<'PY'
import hashlib
import json
from pathlib import Path
import sys

source = Path(sys.argv[1])
metadata = json.loads((source / 'LICENSE.upstream.json').read_text())
content = (source / 'LICENSE.upstream').read_bytes()
if (metadata['version'] != sys.argv[2]
        or len(content) != metadata['size_bytes']
        or hashlib.sha256(content).hexdigest() != metadata['sha256']):
    raise SystemExit('Vendored Stirling license version or checksum does not match')
Path('/opt/stirling-pdf/LICENSE').write_bytes(content)
PY

cp "$WEB_SOURCE_DIR/serve-static.py" "$WEB_INSTALL_DIR/serve-static.py"
install -m 0755 "$(dirname "${BASH_SOURCE[0]}")/run-web-apps.sh" /usr/local/bin/free-desktop-web
ln -sf /usr/local/bin/free-desktop-web /usr/local/bin/run-web-apps.sh
for app in vue react drawdb stirling; do
  case "$app" in
    vue) title='Vue Development';;
    react) title='React Development';;
    drawdb) title='drawDB';;
    stirling) title='Stirling PDF';;
  esac
  cat > "/usr/share/applications/free-desktop-${app}.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$title
Comment=Start the local service and open its browser interface
Exec=/usr/local/bin/free-desktop-web open $app
Icon=applications-internet
Terminal=false
Categories=Development;Office;
EOF
done
echo 'WEB_APPS_INSTALL=PASS (build and dependency checks; run web smoke test for functional acceptance)'
