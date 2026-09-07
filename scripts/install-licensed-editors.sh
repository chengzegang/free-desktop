#!/usr/bin/env bash
# Install a user-provided Linux editor archive without downloading or activating it.
# Use Ubuntu's Python explicitly so a project virtualenv cannot change extraction.
set -euo pipefail
exec /usr/bin/python3 - "$@" <<'PY'
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shlex
import shutil
import stat
import struct
import sys
import tarfile
import tempfile
import zipfile


def fail(message):
    raise ValueError(message)


def safe_zip_extract(archive, destination):
    """Preserve Unix modes and internal links without extracting outside staging."""
    with zipfile.ZipFile(archive) as bundle:
        entries = []
        link_paths = set()
        names = set()
        for member in bundle.infolist():
            name = member.filename
            path = PurePosixPath(name)
            if (path.is_absolute() or ".." in path.parts or "\\" in name
                    or any(ord(char) < 32 for char in name)):
                fail(f"Unsafe ZIP entry: {name!r}")
            if not path.parts:
                continue
            if path in names:
                fail(f"Duplicate ZIP entry: {name!r}")
            names.add(path)
            mode = member.external_attr >> 16
            kind = stat.S_IFMT(mode)
            if kind not in (0, stat.S_IFREG, stat.S_IFDIR, stat.S_IFLNK):
                fail(f"Unsupported ZIP entry type: {name!r}")
            if stat.S_ISLNK(mode):
                link_paths.add(path)
            entries.append((member, path, mode))

        # No ordinary file may be written through an archive-provided symlink.
        for _, path, _ in entries:
            if any(parent in link_paths for parent in path.parents):
                fail(f"ZIP entry has a symlink parent: {path}")

        links = []
        for member, path, mode in entries:
            target = destination.joinpath(*path.parts)
            target.parent.mkdir(parents=True, exist_ok=True)
            if stat.S_ISLNK(mode):
                link = bundle.read(member).decode("utf-8")
                if (Path(link).is_absolute() or "\\" in link
                        or any(ord(char) < 32 for char in link)):
                    fail(f"Unsafe ZIP symlink: {path}")
                resolved = (target.parent / link).resolve()
                if not resolved.is_relative_to(destination):
                    fail(f"ZIP symlink escapes installation directory: {path}")
                links.append((target, link))
            elif member.is_dir() or stat.S_ISDIR(mode):
                target.mkdir(parents=True, exist_ok=True)
                target.chmod(0o755)
            else:
                with bundle.open(member) as source, target.open("xb") as output:
                    shutil.copyfileobj(source, output, 1024 * 1024)
                # Retain execute permissions; never preserve setuid/setgid bits.
                target.chmod((mode & 0o777) or 0o644)

        for target, link in links:
            target.symlink_to(link)
        for target, _ in links:
            if not target.resolve().is_relative_to(destination):
                fail(f"ZIP symlink chain escapes installation directory: {target}")


def main():
    parser = argparse.ArgumentParser(
        description="Install a locally supplied, authorized Linux Unity/UE archive. "
                    "No downloads, login, activation, or license bypass are performed.")
    parser.add_argument("editor", choices=("unity", "unreal"))
    parser.add_argument("archive", type=Path, help="local .tar.xz/.tar.gz/.tar/.zip file")
    parser.add_argument("version", help="installation directory label, e.g. 6000.0.0f1 or 5.6")
    parser.add_argument("--sha256", help="expected SHA-256 from a trusted source")
    parser.add_argument("--install-root", type=Path, default=Path("/opt/licensed-editors"))
    args = parser.parse_args()
    if sys.version_info < (3, 12):
        fail("Ubuntu 24.04 Python 3.12 or newer is required for filtered TAR extraction.")
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._+-]*", args.version):
        fail("Version must be a plain directory label, without spaces or slashes.")
    if args.sha256 and not re.fullmatch(r"[a-fA-F0-9]{64}", args.sha256):
        fail("--sha256 must contain exactly 64 hexadecimal characters.")

    archive = args.archive.expanduser().resolve(strict=True)
    if not archive.is_file():
        fail("Archive must be a local regular file.")
    with archive.open("rb") as source:
        digest = hashlib.file_digest(source, "sha256").hexdigest()
    if args.sha256 and digest != args.sha256.lower():
        fail("Archive SHA-256 does not match; nothing was installed.")

    base = args.install_root.expanduser().resolve() / args.editor
    base.mkdir(parents=True, exist_ok=True)
    target = base / args.version
    if target.exists() or target.is_symlink():
        fail(f"Destination already exists; choose a new version label: {target}")

    # Extraction happens in a fresh sibling directory; failure leaves no partial install.
    stage = Path(tempfile.mkdtemp(prefix=".install-", dir=base))
    try:
        payload = stage / "payload"
        payload.mkdir()
        if zipfile.is_zipfile(archive):
            safe_zip_extract(archive, payload)
        elif tarfile.is_tarfile(archive):
            with tarfile.open(archive, "r:*") as bundle:
                bundle.extractall(payload, filter="data")
        else:
            fail("Only local TAR and ZIP archives are supported; installers are not executed.")

        suffix = (Path("Editor/Unity") if args.editor == "unity"
                  else Path("Engine/Binaries/Linux/UnrealEditor"))
        candidates = [path for path in payload.rglob(suffix.name)
                      if path.is_file() and path.parts[-len(suffix.parts):] == suffix.parts]
        if len(candidates) != 1:
            fail(f"Expected exactly one {suffix}; found {len(candidates)}. "
                 "Supply the complete Linux editor archive, not modules or source code.")
        binary = candidates[0]
        if not binary.resolve().is_relative_to(payload):
            fail("Editor executable resolves outside the archive.")
        with binary.open("rb") as executable:
            header = executable.read(20)
        if (len(header) < 20 or header[:6] != b"\x7fELF\x02\x01"
                or struct.unpack_from("<H", header, 18)[0] != 62):
            fail("Editor must be a native Linux x86-64 ELF executable.")
        binary.chmod(binary.stat().st_mode & 0o777 | 0o111)
        relative_binary = binary.relative_to(stage)
        launch = ["#!/usr/bin/env bash", "set -euo pipefail"]
        if args.editor == "unreal":
            launch.extend([
                'if [[ "$(id -u)" == 0 ]]; then',
                '  echo "Unreal Editor must be launched as a non-root user. See docs/licensed-editors.md." >&2',
                "  exit 77",
                "fi",
            ])
        launch.extend([
            'editor_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"',
            'exec "$editor_dir"/' + shlex.quote(str(relative_binary)) + ' "$@"',
        ])
        (stage / "launch").write_text("\n".join(launch) + "\n")
        (stage / "launch").chmod(0o755)
        metadata = {
            "editor": args.editor, "version_label": args.version,
            "archive_filename": archive.name, "archive_sha256": digest,
            "expected_sha256_verified": bool(args.sha256),
            "installed_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
            "binary": str(relative_binary), "validation": "archive_layout_and_elf_header_only",
            "license_activated": False, "runtime_validated": False,
        }
        (stage / "installation.json").write_text(json.dumps(metadata, indent=2) + "\n")
        # mkdtemp creates 0700; allow an explicitly chosen non-root UE user to read it.
        stage.chmod(0o755)
        stage.rename(target)
    finally:
        if stage.exists():
            shutil.rmtree(stage)

    print(f"Installed files: {target}")
    print(f"Launcher: {target / 'launch'}")
    print(f"SHA-256: {digest}")
    print("Installation layout checked. Activation, GPU, GUI and runtime are not validated.")
    if args.editor == "unreal":
        print("Unreal Editor launch requires an explicitly selected non-root user.")


try:
    main()
except (ValueError, OSError, RuntimeError, tarfile.TarError, zipfile.BadZipFile) as error:
    print(f"install-licensed-editors: {error}", file=sys.stderr)
    sys.exit(1)
PY
