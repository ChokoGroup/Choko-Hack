"""Prepare a FEL test copy of a boot prefix or disk image."""

import argparse
from hashlib import sha256
from pathlib import Path
from shutil import copyfileobj
import stat
from struct import pack_into, unpack_from


PACKAGE = Path(__file__).resolve().parent / "usb-check"
PREFIX_SIZE = 1024 * 1024
BOOT_OFFSET = 8192
SPL_END = 32768
CHECKSUM_SEED = 0x5F0A6C39


def check_mbr(prefix, size=None):
    if prefix[510:512] != b"\x55\xaa":
        raise ValueError("Expected an MBR disk layout")
    partitions = []
    for entry in range(446, 510, 16):
        kind = prefix[entry + 4]
        start, length = unpack_from("<II", prefix, entry + 8)
        if kind:
            partitions.append((kind, start, length))
        elif start or length:
            raise ValueError("Unexpected partition metadata")
    if (len(partitions) != 2 or partitions[0][0] not in (0x06, 0x0B, 0x0C, 0x0E)
            or partitions[1][0] != 0x83
            or partitions[0][1] not in (2048, 4096)
            or partitions[1][1] < partitions[0][1] + partitions[0][2]
            or any(not length for _, _, length in partitions)
            or (size is not None and (partitions[1][1] + partitions[1][2]) * 512 > size)):
        raise ValueError("Expected the verified CHA FAT boot plus Linux partition layout")


def boot_hash(prefix):
    return sha256(prefix[BOOT_OFFSET:]).hexdigest()


def stage(prefix, undo):
    check_mbr(prefix)
    before, after = ("patched", "stock") if undo else ("stock", "patched")
    # Use the same exact layouts as the release installer.
    installer = PACKAGE.parent / "installer" / "fel.sh"
    hashes = dict(line[4:].split("=", 1) for line in installer.read_text().splitlines()
                  if line.startswith("fel_") and "=" in line)
    observed = boot_hash(prefix)
    layout = next((name for name in ("", "factory_", "expanded_")
                   if hashes[name + before] == observed), None)
    if layout is None:
        raise ValueError(f"Boot area does not match the supported {before} layout")
    table = "fel-spl-delta-2021.tsv" if layout == "expanded_" else "fel-spl-delta.tsv"
    result = bytearray(prefix)
    for line in (PACKAGE / table).read_text().splitlines():
        address, original, replacement = line.split()
        address = int(address)
        replacement = bytes.fromhex(replacement)
        original = bytes(len(replacement)) if original == "zeros" else bytes.fromhex(original)
        if len(original) != len(replacement) or not (BOOT_OFFSET <= address < SPL_END):
            raise ValueError("Unexpected patch range")
        if address == BOOT_OFFSET + 12:
            continue  # Recalculate the checksum, including variant-specific bytes.
        old, new = (replacement, original) if undo else (original, replacement)
        end = address + len(old)
        if end > SPL_END or result[address:end] != old:
            raise ValueError("Unexpected source bytes at a patch range")
        result[address:end] = new

    spl = result[BOOT_OFFSET:SPL_END]
    stored_checksum = unpack_from("<I", spl, 12)[0]
    words = unpack_from(f"<{len(spl) // 4}I", spl)
    checksum = (sum(words) - stored_checksum + CHECKSUM_SEED) & 0xFFFFFFFF
    pack_into("<I", result, BOOT_OFFSET + 12, checksum)
    if boot_hash(result) != hashes[layout + after]:
        raise ValueError(f"Result does not match the verified {after} layout")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--undo", action="store_true")
    parser.add_argument("--disk-image", action="store_true",
                        help="Copy a full disk image and change its verified SPL only")
    args = parser.parse_args()
    try:
        info = args.input.stat()
        if not stat.S_ISREG(info.st_mode):
            raise ValueError("Input must be a regular file")
        if args.disk_image and info.st_size <= PREFIX_SIZE:
            raise ValueError("Input must be a complete disk image")
        if not args.disk_image and info.st_size != PREFIX_SIZE:
            raise ValueError("Input must be a 1 MiB boot-prefix copy")
        with args.input.open("rb") as source:
            prefix = source.read(PREFIX_SIZE)
            if len(prefix) != PREFIX_SIZE:
                raise ValueError("Could not read the complete boot prefix")
            if args.disk_image:
                check_mbr(prefix, info.st_size)
            result = stage(prefix, args.undo)
            output = args.output.open("x+b")
            try:
                with output:
                    output.write(result)
                    if args.disk_image:
                        copyfileobj(source, output, PREFIX_SIZE)
                    if output.tell() != info.st_size:
                        raise ValueError("Output size differs from the source")
                    output.seek(0)
                    if output.read(PREFIX_SIZE) != result:
                        raise ValueError("Output boot prefix failed verification")
            except (OSError, ValueError):
                args.output.unlink()
                raise
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    print(f"Verified {'stock' if args.undo else 'patched'} boot prefix in {args.output}")


if __name__ == "__main__":
    main()
