# Desktop installation notes

Reviewed on 2026-09-07 for Ubuntu 24.04, Linux amd64, and default UID 0.
The lock file is `config/desktop-assets.json`; each downloaded artifact has an
exact version, a fixed original URL, and a mandatory SHA256 or SHA512 checksum.
The Slicer publisher exposes SHA512, which is retained directly. Zotero and WPS
SHA256 values were calculated from complete downloads from their official sites;
the remaining application hashes come from official checksums or GitHub release
asset metadata. A lock is integrity evidence, not GUI acceptance evidence.

## Dockerfile integration

Install the ordinary Ubuntu packages in the main Dockerfile. This module handles
the vendor browsers/editor and the downloadable applications:

```dockerfile
COPY config/desktop-assets.json /opt/free-desktop/config/desktop-assets.json
COPY scripts/install-desktop-extras.sh /opt/free-desktop/scripts/install-desktop-extras.sh
COPY scripts/extract-appimage.py /opt/free-desktop/scripts/extract-appimage.py
RUN bash /opt/free-desktop/scripts/install-desktop-extras.sh vendor
RUN bash /opt/free-desktop/scripts/install-desktop-extras.sh extras
```

The `vendor` phase installs Chrome, Edge, VS Code, and Mozilla's Firefox DEB
(Ubuntu's Firefox package is a Snap transition and is explicitly excluded).
Vendor packages are downloaded by exact URL, hash checked, and passed to APT as
local DEB files. Their official signed repositories are configured for subsequent
updates. Google/Microsoft/Mozilla signing keys themselves have SHA256 locks.
During each local DEB installation, APT reads only `ubuntu.sources` to resolve
missing system dependencies. This prevents a vendor repository's same-version
DEB from replacing the checked file; all vendor source files remain configured
for normal updates after installation. Unity Hub uses the same procedure.

The `extras` phase installs WPS and draw.io DEBs, Godot, GIMP with PhotoGIMP,
FreeCAD, LibrePCB, Zotero, 3D Slicer, and Fiji. All extracted applications remain
under `/opt/free-desktop/apps`; launchers are under `/usr/local/bin`. AppImages
are extracted during the build using `extract-appimage.py` plus `unsquashfs` and
run through their `AppRun`. The helper reads the type-2 ELF/SquashFS layout without
executing the AppImage runtime, whose static-PIE ELF was observed to fail under
the current Docker amd64 emulator. Extraction excludes filesystem extended
attributes, including the GIMP archive's SELinux host labels, which cannot be
reapplied by an ordinary BuildKit container; file contents and executable modes
are retained. Neither FUSE nor a privileged container is
required. Extraction or a missing executable fails the
build. A copy of the input lock is saved in
`/opt/free-desktop/install-manifests/desktop-{vendor,extras}.json`.

`validate` checks the lock without installing. `prefetch` downloads and verifies
every locked artifact without requiring root; it can run on a build host before
the Docker build. Example:

```bash
DESKTOP_ASSET_CACHE="$PWD/asset-cache" bash scripts/install-desktop-extras.sh prefetch
```

## Configurable download sources

| Variable | Default / meaning |
| --- | --- |
| `DESKTOP_ASSET_MANIFEST` | Installer-adjacent `../config/desktop-assets.json` |
| `DESKTOP_ASSET_CACHE` | `/var/cache/free-desktop/assets` |
| `DESKTOP_ASSET_BASE_URL` | Empty: use each official URL. Otherwise fetch `<base>/<locked-filename>`, retaining the original checksum. HTTP and `file://` bases are also supported for a local controlled build cache. |
| `DESKTOP_DOWNLOAD_TIMEOUT` | 3600 seconds per artifact; up to 64 attempts with resume, stopping after six attempts without progress |
| `CHROME_APT_URI` | `https://dl.google.com/linux/chrome/deb` |
| `MICROSOFT_APT_URI` | `https://packages.microsoft.com`; paths `/repos/edge` and `/repos/code` are appended |
| `FIREFOX_APT_URI` | `https://packages.mozilla.org/apt` |

The main Dockerfile must declare/pass any of these intended as Docker build args;
shell environment variables are not automatically forwarded by Docker. Ubuntu
APT, npm, and pip mirrors are configured by the main Dockerfile separately.
An alternate vendor APT mirror must preserve original signed repository metadata.
Changing a download server never disables checksum validation. Upgrading a
version means reviewing and updating both URL and checksum in the lock.

Slicer uses its official Kitware **file** download endpoint. The public item
download endpoint advertised a full-file `Content-Range` for a nonzero range in the
2026-09-07 DSW probe, which prevented curl from resuming an interrupted download.
The selected file's official metadata matches the locked name, 498,683,944-byte
size, and SHA512; first and nonzero 1 MiB ranges returned the exact requested
`Content-Range`. The version and checksum are unchanged. This transport probe
does not replace the installer's mandatory full-file checksum verification.

WPS currently uses a public JavaScript timestamp signature on its official Linux
download page. The installer follows that same public download flow at build
time for the locked 12.1.2.28080 package, then verifies its SHA256. It does not
store the short-lived signed URL. If WPS changes that public flow, the build
fails with instructions to refresh the installer or supply the identical package
through `DESKTOP_ASSET_BASE_URL`. No account cookies or credentials are used.

## Ubuntu packages and shared dependencies

The main Dockerfile owns LibreOffice, TeX Live, Inkscape, Blender, Audacity,
Shotcut, Spyder, KiCad, QGIS, and GRASS, plus CLI tools and the desktop session.
Ubuntu APT versions are distribution versions, not necessarily the newest
upstream releases. FreeCAD is an official AppImage because the live Noble APT
build had no installable `freecad` candidate.

Before running this module, install `ca-certificates curl gnupg python3 unzip
xz-utils tar bsdextrautils binutils squashfs-tools` plus desktop runtime libraries. WPS's
upstream `postinst` calls `hexdump` and `readelf` without declaring their packages
in its DEB dependencies; `bsdextrautils` and `binutils` provide those commands.
The installer checks them before starting the extras installation, and does not
alter WPS's maintainer scripts or suppress a dpkg failure.
For the downloaded software include
`libglu1-mesa libpulse-mainloop-glib0 libnss3 libasound2t64 qt5dxcb-plugin
libgtk-3-0t64 libglib2.0-0t64 libgl1 libegl1 libgl1-mesa-dri libgbm1 libx11-6
libxext6 libxi6 libxrender1 libxtst6 libfreetype6 fontconfig`. APT resolves
additional declared DEB dependencies; never mask a failed dependency resolution.

Slicer specifically documents the first five libraries for Ubuntu 24.04. It
requires a UTF-8 locale, an X11 display, and OpenGL 3.2+ for 3D rendering.
LibrePCB bundles Qt6 and other libraries and uses relative paths; keep its full
directory together and do not export its library directory globally. Fiji's
stable archive includes its JVM; retain that JVM and all of `Fiji.app`.

## PhotoGIMP is a GIMP configuration patch

PhotoGIMP 3.1 requires GIMP 3.0 or newer. The Ubuntu 24.04 GIMP 2.10 package is
therefore not the runtime selected here. The image uses the official GIMP 3.2.4
AppImage, extracts it, and seeds PhotoGIMP's upstream `GIMP/3.0` configuration
under `/root/.config` and `/etc/skel/.config`. GIMP 3.2 retains the `3.0`
configuration directory. The upstream patch's Flatpak-only `.desktop` command
is rewritten to `/usr/local/bin/gimp %U` and its icons are retained.
`photogimp` and `gimp` launch the same GIMP runtime. PhotoGIMP is never counted as
a separate independently installed image editor.

## Root launch and persistence boundaries

The main entrypoint/root wrappers must supply appropriate sandbox arguments for
Chromium/Electron applications: Chrome, Edge, VS Code, and draw.io. VS Code also
needs a writable user-data directory when launched as root. Slicer's Qt WebEngine
may need `QTWEBENGINE_DISABLE_SANDBOX=1` in its launcher when run as root. Do not
mistake installation or `--version` success for GUI usability; smoke-test the
actual launchers under the container desktop session.

Persistent user data belongs in root's home or mounted workspace; for example,
Zotero uses `/root/.zotero` and `/root/Zotero`. A bind mount over `/root` hides the
baked PhotoGIMP settings, so the main entrypoint must seed empty homes from
`/etc/skel` if that deployment mode is supported.

## Scope and validation

This module intentionally does not install Unity/Unity Hub, Vue/React,
Stirling PDF, or drawDB; those have separate installation or service
modules. No entry in that group is implied to be installed by this script.
WPS, Chrome, Edge, and the Microsoft VS Code build are public downloads with
their own license terms; being downloadable does not mean they are open source.

Fresh Ubuntu image build and GUI smoke-test results must be recorded by the
image pipeline. At this module's authoring stage the evidence is official asset
metadata, complete downloads for selected files, archive structure inspection,
and static installer checks. It does not claim every GUI workflow was exercised.
The downloader also passed a local mirror positive control and an intentionally
wrong-checksum negative control: the valid file was accepted; the mismatching
file aborted without being promoted into the verified cache.

## Official references

- [Chrome Linux signing keys](https://www.google.com/linuxrepositories/)
- [Chrome stable DEB metadata](https://dl.google.com/linux/chrome/deb/dists/stable/main/binary-amd64/Packages)
- [Microsoft Linux repositories](https://learn.microsoft.com/en-us/linux/packages)
- [VS Code on Linux](https://code.visualstudio.com/docs/setup/linux)
- [Mozilla Firefox DEB installation](https://support.mozilla.org/en-US/kb/install-firefox-linux)
- [WPS Linux downloads](https://www.wps.cn/product/wpslinux/)
- [draw.io desktop releases](https://github.com/jgraph/drawio-desktop/releases/tag/v31.4.4)
- [Godot 4.7.2 archive](https://godotengine.org/download/archive/4.7.2-stable/)
- [GIMP downloads](https://www.gimp.org/downloads/)
- [GIMP 3.2 Linux checksums](https://download.gimp.org/gimp/v3.2/linux/SHA256SUMS)
- [PhotoGIMP 3.1](https://github.com/Diolinux/PhotoGIMP/releases/tag/3.1)
- [FreeCAD official releases](https://github.com/FreeCAD/FreeCAD/releases)
- [LibrePCB Linux installation](https://librepcb.org/docs/installation/linux/)
- [LibrePCB 2.1.1 checksums](https://download.librepcb.org/releases/2.1.1/sha256sums.txt)
- [Zotero installation](https://www.zotero.org/support/installation)
- [Zotero system requirements](https://www.zotero.org/support/system_requirements)
- [Slicer downloads](https://download.slicer.org/)
- [Slicer Ubuntu 24.04 prerequisites](https://slicer.readthedocs.io/en/latest/user_guide/getting_started.html#ubuntu-24-04-noble-numbat)
- [Slicer locked package metadata](https://slicer-packages.kitware.com/api/v1/item/6a6159372eb3d967f032505f/files)
- [Fiji downloads](https://imagej.net/software/fiji/downloads)
- [Fiji fixed stable archive](https://downloads.imagej.net/fiji/archive/stable/20260307-1417/)
- [Fiji fixed stable checksum](https://downloads.imagej.net/fiji/archive/stable/20260307-1417/fiji-stable-linux64-jdk.zip.sha256)
