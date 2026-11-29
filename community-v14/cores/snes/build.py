#!/usr/bin/env python3
"""SPDX-License-Identifier: MIT. Build a private CHA core from pinned sources."""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import tarfile
import urllib.request

ROOT = Path(__file__).resolve().parent
REVISION = "a79dfe9047e7fec58808aefe48ad2bf499c7af11"
SOURCE_URL = "https://codeload.github.com/libretro/snes9x2005/tar.gz/" + REVISION
SOURCE_SHA256 = "ed988a94a83ac67c2f8afa89dd7d444e61dc2f47ab9e4c75d8c90a46ce779975"
LIBC_URL = ("https://archive.debian.org/debian/pool/main/c/cross-toolchain-base/"
            "libc6-armhf-cross_2.28-7cross1_all.deb")
LIBC_SHA256 = "97017bbefac6556df27f3416a66433e2ec58d5a81a7c9a183cbb0117a2ac2dff"


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(command, **kwargs):
    print("+", " ".join(map(str, command)), flush=True)
    return subprocess.run(list(map(str, command)), check=True, **kwargs)


def fetch(url, destination, expected):
    destination.parent.mkdir(parents=True, exist_ok=True)
    if not destination.exists():
        temporary = destination.with_suffix(destination.suffix + ".partial")
        try:
            with urllib.request.urlopen(url, timeout=60) as response:
                with temporary.open("wb") as output:
                    shutil.copyfileobj(response, output)
            if sha256(temporary) != expected:
                raise RuntimeError("Download checksum mismatch: " + url)
            temporary.replace(destination)
        finally:
            if temporary.exists():
                temporary.unlink()
    if sha256(destination) != expected:
        raise RuntimeError("Cached file checksum mismatch: " + str(destination))


def unpack_source(archive, destination):
    """Extract regular files and directories only; strip one archive root."""
    destination.mkdir(parents=True, exist_ok=False)
    with tarfile.open(archive, "r:gz") as source:
        for member in source:
            parts = PurePosixPath(member.name).parts
            if not parts or parts[0] != "snes9x2005-" + REVISION:
                raise RuntimeError("Unexpected source archive root")
            if len(parts) == 1:
                continue
            if ".." in parts or PurePosixPath(member.name).is_absolute():
                raise RuntimeError("Unsafe archive path")
            target = destination.joinpath(*parts[1:])
            if member.isdir():
                target.mkdir(parents=True, exist_ok=True)
            elif member.isfile():
                target.parent.mkdir(parents=True, exist_ok=True)
                with source.extractfile(member) as data, target.open("wb") as output:
                    shutil.copyfileobj(data, output)
                target.chmod(member.mode & 0o777)
            else:
                raise RuntimeError("Unexpected archive member type: " + member.name)


def apply_adapter(source):
    target = source / "libretro.c"
    original = target.read_text()
    if "cha_video_refresh" in original:
        raise RuntimeError("Source is already modified; use a fresh work directory")
    audio = "#define AUDIO_SAMPLE_RATE       32040"
    normal = "video_cb(GFX.Screen, IPPU.RenderedScreenWidth, IPPU.RenderedScreenHeight, GFX.Pitch);"
    duplicate = "video_cb(NULL, IPPU.RenderedScreenWidth, IPPU.RenderedScreenHeight, GFX.Pitch);"
    if original.count(audio) != 1 or original.count(normal) != 1 or original.count(duplicate) != 2:
        raise RuntimeError("Pinned source does not match the expected adapter locations")
    modified = original.replace(audio, "#define AUDIO_SAMPLE_RATE       44100")
    modified = modified.replace("void retro_run(void)",
                                '#include "cha_video.h"\n\nvoid retro_run(void)', 1)
    modified = modified.replace(normal, normal.replace("video_cb(", "cha_video_refresh(", 1))
    modified = modified.replace(duplicate, duplicate.replace("video_cb(", "cha_video_refresh(", 1))
    target.write_text(modified)
    shutil.copyfile(ROOT / "src/cha_video.h", source / "cha_video.h")
    return {"file": "libretro.c", "original_sha256": hashlib.sha256(original.encode()).hexdigest(),
            "modified_sha256": sha256(target)}


def validate_binary(core, readelf):
    header = subprocess.check_output([readelf, "-h", str(core)], text=True)
    if "ARM" not in header or "hard-float ABI" not in header:
        raise RuntimeError("Output is not ARM hard-float ELF")
    versions = subprocess.check_output([readelf, "--version-info", str(core)], text=True)
    if "GLIBC_PRIVATE" in versions:
        raise RuntimeError("Output depends on a private glibc ABI")
    required = sorted(set(re.findall(r"GLIBC_(\d+\.\d+(?:\.\d+)?)", versions)),
                      key=lambda value: tuple(map(int, value.split("."))))
    if not required or any(tuple(map(int, version.split("."))) > (2, 28) for version in required):
        raise RuntimeError("Output needs a glibc version newer than 2.28: " + repr(required))
    dynamic = subprocess.check_output([readelf, "-d", str(core)], text=True)
    needed = re.findall(r"Shared library: \[(.*?)\]", dynamic)
    unexpected = set(needed) - {"libc.so.6", "libm.so.6", "libgcc_s.so.1",
                                "ld-linux-armhf.so.3"}
    if unexpected:
        raise RuntimeError("Unexpected runtime dependencies: " + repr(unexpected))
    return {"required_glibc_versions": required, "needed_libraries": needed}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work-dir", type=Path, default=ROOT / "build")
    parser.add_argument("--output-dir", type=Path, default=ROOT / "dist")
    parser.add_argument("--cc", default="arm-linux-gnueabihf-gcc")
    parser.add_argument("--readelf", default="arm-linux-gnueabihf-readelf")
    parser.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    for tool in (args.cc, args.readelf, "make", "dpkg-deb"):
        if not shutil.which(tool):
            parser.error("Missing prerequisite: " + tool)
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    work = args.work_dir.resolve()
    output = args.output_dir.resolve()
    source = work / "source"
    if source.exists():
        parser.error("Use a fresh --work-dir; source already exists: " + str(source))
    cache = work / "cache"
    fetch(SOURCE_URL, cache / "source.tar.gz", SOURCE_SHA256)
    fetch(LIBC_URL, cache / "glibc.deb", LIBC_SHA256)
    unpack_source(cache / "source.tar.gz", source)
    sysroot = work / "sysroot"
    run(["dpkg-deb", "-x", cache / "glibc.deb", sysroot])
    libraries = sysroot / "usr/arm-linux-gnueabihf/lib"
    for library in ("libc.so.6", "libm.so.6"):
        if not (libraries / library).is_file():
            raise RuntimeError("Missing public target library: " + library)
    changes = apply_adapter(source)
    # Keep Makefile's own -O2/defines; add ARM ABI flags through the environment.
    flags = "-std=gnu99 -D_TIME_BITS=32 -mcpu=cortex-a7 -mfpu=neon-vfpv4 -mfloat-abi=hard"
    environment = dict(os.environ, CFLAGS=flags)
    with (work / "compile.log").open("w") as log:
        run(["make", "-j" + str(args.jobs), "platform=unix", "LOAD_FROM_MEMORY=0",
             "CC=" + args.cc, "GIT_VERSION="], cwd=source, env=environment,
            stdout=log, stderr=subprocess.STDOUT)
    compat = work / "cha_stat.o"
    run([args.cc, "-fPIC", "-O2", *flags.split(), "-c", ROOT / "src/cha_stat.c", "-o", compat])
    objects = sorted((source / "source").glob("*.o"))
    objects += [source / "libretro.o"] + sorted((source / "libretro-common").rglob("*.o"))
    objects += [compat]
    output.mkdir(parents=True, exist_ok=True)
    core = output / "snes9x2005-cha.so"
    run([args.cc, "-shared", "-fPIC", "-Wl,--no-undefined",
         "-Wl,--version-script=" + str(source / "link.T"), "-o", core, *objects,
         "-L" + str(libraries), "-Wl,--no-as-needed", "-l:libm.so.6", "-l:libc.so.6"])
    validation = validate_binary(core, args.readelf)
    shutil.copyfile(source / "copyright", output / "UPSTREAM-COPYRIGHT.txt")
    shutil.copyfile(ROOT / "LICENSE", output / "ADAPTER-LICENSE.txt")
    manifest = {
        "builder_version": "0.1.0-source-preview",
        "upstream_repository": "https://github.com/libretro/snes9x2005",
        "upstream_revision": REVISION, "upstream_archive_sha256": SOURCE_SHA256,
        "target_libraries_url": LIBC_URL, "target_package_sha256": LIBC_SHA256,
        "sha256": sha256(core), "bytes": core.stat().st_size, "source_change": changes,
        "audio_sample_rate": 44100, "video": "fixed 256x224 packed RGB565",
        "capcom_files_used": False, "compiled_core_publication_cleared": False,
        "compiler": subprocess.check_output([args.cc, "--version"], text=True).splitlines()[0],
        **validation,
    }
    (output / "BUILD-MANIFEST.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print("\nPrivate build complete:", core)
    print("Keep dist/ and build/ out of the public source package.")
    print("The licence review described in LICENSING.md still applies to binary distribution.")


if __name__ == "__main__":
    main()
