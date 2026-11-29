#!/usr/bin/env python3
"""SPDX-License-Identifier: MIT."""
from pathlib import Path
import ast
import os
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
for relative in ("build.py", "package_source.py", "tests/run.py"):
    ast.parse((ROOT / relative).read_text(), filename=relative)
with tempfile.TemporaryDirectory(prefix="cha-snes-check-") as temporary:
    temporary = Path(temporary)
    executable = temporary / "video-test"
    subprocess.run([os.environ.get("HOST_CC", "cc"), "-std=c99", "-O2", "-Wall",
                    "-Wextra", str(ROOT / "tests/test_video.c"), "-o", str(executable)],
                   check=True)
    subprocess.run([str(executable)], check=True)
    archive = temporary / "source.zip"
    subprocess.run([sys.executable, str(ROOT / "package_source.py"),
                    "--output", str(archive)], check=True)
    with zipfile.ZipFile(archive) as source:
        names = source.namelist()
        assert len(names) == 18
        assert {"core-builder.lib.sh", "cps3-builder/debian-armhf.tsv",
                "snes-builder/build-on-cha.sh", "snes-builder/src/cha_video.h",
                "snes-builder/src/cha_stat.c"} <= set(names)
        forbidden = (".so", ".dll", ".exe", ".zip", ".sfc", ".smc", ".ogg", ".png", ".deb")
        assert not any(name.lower().endswith(forbidden) for name in names)
        assert not any("/build/" in name or "/dist/" in name for name in names)
print("PASS: video adapter boundaries, RGB565 averaging and source-only packaging")
