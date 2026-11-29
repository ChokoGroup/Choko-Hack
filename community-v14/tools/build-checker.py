"""Build the Choko USB-discoverable read-only checker from this repository."""

import argparse
from hashlib import sha256
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


ROOT = Path(__file__).resolve().parent.parent
FILES = ("check.sh", "usb_exec.sh", "legacy-settings.awk", "fel-status.sh",
         "fel-layout.tsv", "fel-spl-delta.tsv")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(args.output, "x") as archive:
        for name in FILES:
            info = ZipInfo(f"CHA Update Check/{name}")
            info.create_system = 3
            info.external_attr = (0o100755 if name.endswith(".sh") else 0o100644) << 16
            content = (ROOT / "usb-check" / name).read_bytes().replace(b"\r\n", b"\n")
            archive.writestr(info, content, compress_type=ZIP_DEFLATED)
    with ZipFile(args.output) as archive:
        if archive.testzip() is not None:
            raise ValueError("ZIP integrity check failed")
    print(f"{sha256(args.output.read_bytes()).hexdigest()}  {args.output.name}")


if __name__ == "__main__":
    main()
