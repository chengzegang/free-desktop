#!/usr/bin/env python3
"""Extract a type-2 AppImage without running its embedded ELF launcher.

The SquashFS payload follows the ELF data. Reading that offset
also works when an architecture emulator cannot execute the AppImage launcher.
The caller must verify the upstream download checksum before using this helper.
"""

import argparse
import struct
import subprocess
from pathlib import Path


def squashfs_offset(path: Path) -> int:
    with path.open("rb") as stream:
        header = stream.read(64)
        if header[:4] != b"\x7fELF" or header[8:11] != b"AI\x02":
            raise ValueError("Expected an ELF type-2 AppImage")
        endian = {1: "<", 2: ">"}.get(header[5])
        if endian is None:
            raise ValueError("Unsupported ELF byte order")
        if header[4] == 2:
            table = struct.unpack_from(endian + "Q", header, 40)[0]
            entry_size, count = struct.unpack_from(endian + "HH", header, 58)
            count_field, count_format, offset_field = 32, "Q", 24
        elif header[4] == 1:
            table = struct.unpack_from(endian + "I", header, 32)[0]
            entry_size, count = struct.unpack_from(endian + "HH", header, 46)
            count_field, count_format, offset_field = 20, "I", 16
        else:
            raise ValueError("Unsupported ELF class")
        if not table or not entry_size:
            raise ValueError("ELF section-header table is missing")
        if count == 0:
            # ELF extended section counts are stored in section zero's sh_size.
            stream.seek(table + count_field)
            count = struct.unpack(endian + count_format, stream.read(struct.calcsize(count_format)))[0]
        # Match AppImage/type2-runtime's read_elf32/read_elf64: the ELF may end
        # with its section-header table or with the final section's data.
        # https://github.com/AppImage/type2-runtime/blob/main/src/runtime/runtime.c
        if count == 0:
            raise ValueError("ELF section-header table is empty")
        stream.seek(table + entry_size * (count - 1) + offset_field)
        section_offset, section_size = struct.unpack(
            endian + count_format * 2, stream.read(struct.calcsize(count_format) * 2)
        )
        offset = max(table + entry_size * count, section_offset + section_size)
        if offset >= path.stat().st_size:
            raise ValueError("ELF section-header table exceeds the file")
        stream.seek(offset)
        if stream.read(4) != b"hsqs":
            raise ValueError("No SquashFS payload after the ELF data")
        return offset


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    if args.destination.exists():
        parser.error("destination already exists")
    offset = squashfs_offset(args.image)
    print(f"Extracting verified AppImage SquashFS at offset {offset}", flush=True)
    # Upstream SELinux labels describe the build host and cannot be restored in
    # ordinary BuildKit containers. Preserve file contents/modes, omit xattrs.
    subprocess.run(
        ["unsquashfs", "-no-progress", "-no-xattrs", "-offset", str(offset),
         "-dest", str(args.destination), str(args.image)],
        check=True,
    )


if __name__ == "__main__":
    main()
