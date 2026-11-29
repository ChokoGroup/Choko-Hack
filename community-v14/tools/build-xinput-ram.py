#!/usr/bin/env python3
"""Build the single-player RAM test initramfs from local binaries."""

import argparse
import gzip
from pathlib import Path
import struct
import zlib


def align(data):
    return data + bytes(-len(data) % 4)


def cpio_entry(inode, name, mode, data=b"", major=0, minor=0):
    filename = name.encode("ascii") + b"\0"
    fields = (inode, mode, 0, 0, 1, 0, len(data), 0, 0, major, minor, len(filename), 0)
    return align(b"070701" + b"".join(f"{n:08x}".encode() for n in fields) + filename) + align(data)


def make_image(archive):
    payload = gzip.compress(archive, mtime=0)
    # U-Boot legacy image. Linux, ARM, ramdisk, gzip.
    meta = (0x27051956, 0, 0, len(payload), 0, 0, zlib.crc32(payload), 5, 2, 3, 1)
    header = bytearray(struct.pack(">7I4B32s", *meta, b"CHA XInput RAM probe"))
    struct.pack_into(">I", header, 4, zlib.crc32(header))
    return bytes(header) + payload


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--busybox", type=Path, required=True)
    parser.add_argument("--probe", type=Path, required=True)
    parser.add_argument("--module", type=Path, required=True)
    parser.add_argument("--stock-modules", type=Path, required=True)
    parser.add_argument("--dual", action="store_true")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    src = Path(__file__).resolve().parents[1] / "src"
    init = src / "joystick" / "ram-probe-init.sh"
    directories = (".", "bin", "dev", "proc", "sys", "modules", "run", ".choko")
    entries = [(name, 0o40755, b"", 0, 0) for name in directories]
    entries.extend([
        ("dev/console", 0o20600, b"", 5, 1),
        ("bin/busybox", 0o100755, args.busybox.read_bytes(), 0, 0),
        (".choko/busybox", 0o120777, b"../bin/busybox", 0, 0),
        ("bin/reboot-fel-check", 0o100755, (src / "fel" / "reboot-fel.sh").read_text().encode(), 0, 0),
        ("bin/cha-xinput-probe", 0o100755, args.probe.read_bytes(), 0, 0),
        ("modules/raw_gadget.ko", 0o100644, args.module.read_bytes(), 0, 0),
    ])
    for applet in ("sh", "tr", "cat", "dd", "sha256sum", "touch", "sync"):
        entries.append((f"bin/{applet}", 0o120777, b"busybox", 0, 0))
    stock_modules = (
        "fs/configfs/configfs.ko",
        "drivers/usb/gadget/libcomposite.ko",
        "drivers/usb/gadget/function/usb_f_hid.ko",
    )
    for filename in stock_modules:
        path = args.stock_modules / filename
        entries.append((f"modules/{path.name}", 0o100644, path.read_bytes(), 0, 0))
    entries.append(("init", 0o100755, init.read_text().encode(), 0, 0))
    if args.dual:
        entries.append(("dual-profile", 0o100644, b"", 0, 0))
    entries.append(("TRAILER!!!", 0, b"", 0, 0))
    archive = b"".join(cpio_entry(i, *entry) for i, entry in enumerate(entries, 1))
    args.output.write_bytes(make_image(archive))


if __name__ == "__main__":
    main()
