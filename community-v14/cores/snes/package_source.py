#!/usr/bin/env python3
"""SPDX-License-Identifier: MIT. Produce an allowlisted source-only ZIP."""
from pathlib import Path
import argparse
import hashlib
import json
import zipfile

ROOT = Path(__file__).resolve().parent
FILES = [
    ".gitignore", "LICENSE", "README.md", "LICENSING.md", "BUILDING.md",
    "INSTALLING.md", "VALIDATION.md", "RELEASE-VALIDATION.json", "build.py", "build-on-cha.sh", "package_source.py",
    "src/cha_video.h", "src/cha_stat.c", "tests/test_video.c", "tests/run.py",
]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path,
                        default=ROOT.parent / "CHA-SNES-Community-Builder-0.1.0-source.zip")
    args = parser.parse_args()
    debian = ROOT.parent / "cps3" / "debian-armhf.tsv"
    if not debian.is_file():
        debian = ROOT.parent / "cps3-builder" / "debian-armhf.tsv"
    files = {f"snes-builder/{relative}": ROOT / relative for relative in FILES}
    files.update({"core-builder.lib.sh": ROOT.parent / "core-builder.lib.sh",
                  "cps3-builder/debian-armhf.tsv": debian})
    manifest = []
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(args.output, "w", zipfile.ZIP_DEFLATED) as archive:
        for relative, path in files.items():
            data = path.read_bytes().replace(b"\r\n", b"\n")
            manifest.append({"file": relative, "bytes": len(data),
                             "sha256": hashlib.sha256(data).hexdigest()})
            archive.writestr(relative, data)
        archive.writestr("SOURCE-MANIFEST.json", json.dumps(manifest, indent=2) + "\n")
    print(args.output)
    print("Source only:", len(files), "allowlisted files; no build/, dist/, ROMs or binaries.")


if __name__ == "__main__":
    main()
