"""Build or undo a FEL patch in a 1 MiB regular-file copy. Never open a device."""

import argparse
from hashlib import sha256
from pathlib import Path
import stat
from struct import unpack_from


PACKAGE = Path(__file__).resolve().parent / "usb-check"
PREFIX_SIZE = 1024 * 1024
BOOT_OFFSET = 8192
SPL_END = 32768
CHECKSUM_SEED = 0x5F0A6C39


def check_mbr(prefix):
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
    if (len(partitions) != 2 or [kind for kind, _, _ in partitions] != [0x0C, 0x83]
            or partitions[0][1] != PREFIX_SIZE // 512
            or partitions[1][1] < partitions[0][1] + partitions[0][2]
            or any(not length for _, _, length in partitions)):
        raise ValueError("Expected the verified CHA FAT boot plus Linux partition layout")


def boot_hash(prefix):
    return sha256(prefix[BOOT_OFFSET:]).hexdigest()


def stage(prefix, undo):
    check_mbr(prefix)
    expected = dict(line.split() for line in (PACKAGE / "fel-layout.tsv").read_text().splitlines())
    before, after = ("patched", "stock") if undo else ("stock", "patched")
    if boot_hash(prefix) != expected[before]:
        raise ValueError(f"Boot area does not match the supported {before} layout")

    result = bytearray(prefix)
    for line in (PACKAGE / "fel-spl-delta.tsv").read_text().splitlines():
        address, original, replacement = line.split()
        address = int(address)
        replacement = bytes.fromhex(replacement)
        original = bytes(len(replacement)) if original == "zeros" else bytes.fromhex(original)
        if len(original) != len(replacement) or not (BOOT_OFFSET <= address < SPL_END):
            raise ValueError("Unexpected patch range")
        old, new = (replacement, original) if undo else (original, replacement)
        end = address + len(old)
        if end > SPL_END or result[address:end] != old:
            raise ValueError("Unexpected source bytes at a patch range")
        result[address:end] = new

    if boot_hash(result) != expected[after]:
        raise ValueError(f"Result does not match the verified {after} layout")
    spl = result[BOOT_OFFSET:SPL_END]
    stored_checksum = unpack_from("<I", spl, 12)[0]
    words = unpack_from(f"<{len(spl) // 4}I", spl)
    checksum = (sum(words) - stored_checksum + CHECKSUM_SEED) & 0xFFFFFFFF
    if checksum != stored_checksum:
        raise ValueError("SPL checksum is invalid")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--undo", action="store_true")
    args = parser.parse_args()
    try:
        info = args.input.stat()
        if not stat.S_ISREG(info.st_mode) or info.st_size != PREFIX_SIZE:
            raise ValueError("Input must be a regular 1 MiB boot-prefix copy")
        result = stage(args.input.read_bytes(), args.undo)
        with args.output.open("xb") as f:
            f.write(result)
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    print(f"Verified {'stock' if args.undo else 'patched'} copy written to {args.output}")


if __name__ == "__main__":
    main()
