#!/usr/bin/env python3
"""Build the ARM maintenance boot files for the optional storage resize."""

import argparse
import gzip
from pathlib import Path
import struct
import zlib

ROOT = Path(__file__).resolve().parents[1]
MAGIC = 0x27051956
BOOT_SCRIPT = b"""setenv silent 1
setenv fdt_high ffffffff
setenv bootargs console=ttyS0,115200 console=tty0 root=/dev/mmcblk${mmc_bootdev}p2 rootwait quiet vt.global_cursor_default=0
fatload mmc ${mmc_bootdev} $kernel_addr_r zImage
fatload mmc ${mmc_bootdev} $fdt_addr_r sun8i-h3-orangepi-pc.dtb
if fatload mmc ${mmc_bootdev} $ramdisk_addr_r cha-resize-initrd; then bootz $kernel_addr_r $ramdisk_addr_r $fdt_addr_r; fi
bootz $kernel_addr_r - $fdt_addr_r
"""


def image(data, name, kind, compression=0):
    fields = (MAGIC, 0, 0, len(data), 0, 0, zlib.crc32(data), 5, 2, kind, compression, name)
    fmt = ">7I4B32s"
    header = struct.pack(fmt, *fields)
    header = header[:4] + struct.pack(">I", zlib.crc32(header)) + header[8:]
    return header + data


def newc(entries):
    archive = bytearray()
    for index, (path, mode, data) in enumerate([*entries, ("TRAILER!!!", 0, b"")], 1):
        name = path.encode("ascii") + b"\0"
        fields = (index, mode, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(name), 0)
        archive += b"070701" + "".join(f"{value:08x}" for value in fields).encode("ascii")
        archive += name
        archive += b"\0" * (-len(archive) % 4)
        archive += data
        archive += b"\0" * (-len(archive) % 4)
    return bytes(archive)


def ramdisk_for(init, binaries, applets, data_files=()):
    entries = [(name, 0o040755, b"") for name in ("bin", "boot", "dev", "proc", "sys", "mnt", "work")]
    entries.append(("init", 0o100755, init))
    for name, path in binaries.items():
        contents = path.read_bytes()
        if contents[:6] != b"\x7fELF\x01\x01" or contents[18:20] != b"\x28\x00":
            raise ValueError(f"Expected ARM Linux executable: {path}")
        entries.append((f"bin/{name}", 0o100755, contents))
    for applet in applets:
        entries.append((f"bin/{applet}", 0o120777, b"busybox"))
    for path, data in data_files:
        entries.append((path, 0o100644, data))
    return image(gzip.compress(newc(entries), mtime=0), b"CHA storage maintenance", 3, 1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--busybox", type=Path, required=True)
    parser.add_argument("--e2fsck", type=Path, required=True)
    parser.add_argument("--resize2fs", type=Path, required=True)
    parser.add_argument("--partition-tool", type=Path, required=True)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    binaries = {"busybox": args.busybox, "e2fsck": args.e2fsck, "resize2fs": args.resize2fs,
                "grow-root-partition": args.partition_tool}
    applets = "sh mount umount cat sleep sync reboot cp cmp mv rm".split()
    init = (ROOT / "src/storage/resize-init.sh").read_bytes().replace(b"\r\n", b"\n")
    args.output.mkdir(parents=True, exist_ok=True)
    ramdisk = ramdisk_for(init, binaries, applets)
    script = image(struct.pack(">II", len(BOOT_SCRIPT), 0) + BOOT_SCRIPT, b"CHA storage maintenance", 6)
    (args.output / "cha-resize.scr").write_bytes(script)
    (args.output / "cha-resize-initrd").write_bytes(ramdisk)


if __name__ == "__main__":
    main()
