#!/usr/bin/env python3
"""Assemble the factory and USB installer paths from one staged payload."""

import argparse
import re
import runpy
import struct
from hashlib import sha256
from io import BytesIO
from pathlib import Path
import tarfile
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


ROOT = Path(__file__).resolve().parents[1]
RELEASE_VERSION = "14.1.3"
BASE_FILES = {
    "boot.scr": "09d195e51b94a7a5e4a26b24e7b57ca074a90d116cc070221ee3a9dd88d2c87b",
    "hackinstall.tar.gz": "0306356d2cbb03e8f50ef5da9512fe4cececfb1ba5671deeb65af3a9761220ba",
    "uInitrd-CHA_MOD": "855af96368f974c5ac08a6b7c19ab5c3961334e6bcd439445f3fb38abf58d8e8",
}
SHELL_FILES = {
    "etc/init.d/S11chokopoweroff": "S11chokopoweroff",
    "etc/init.d/S20joystick": "S20joystick.choko",
    "etc/init.d/S20usbcheck": "S20usbcheck",
    "etc/init.d/S21capcom": "S21capcom.choko",
    "etc/init.d/S40network": "S40network.choko",
    ".choko/S20joystick.choko": "S20joystick.choko",
    ".choko/S21capcom.choko": "S21capcom.choko",
    ".choko/S40network.choko": "S40network.choko",
    "usr/sbin/shutdown": "shutdown",
    "opt/capcom/cha-diagnose.sh": "cha-diagnose.sh",
    "opt/capcom/cha-quick-boot.env.sh": "cha-quick-boot.env.sh",
    "opt/capcom/cha-system-controls.env.sh": "cha-system-controls.env.sh",
    "opt/capcom/cha-metadata/env.sh": "metadata-env.sh",
    "opt/capcom/choko-preferences.lib.sh": "choko-preferences.lib.sh",
    "opt/capcom/choko-game-cores.lib.sh": "choko-game-cores.lib.sh",
    "opt/capcom/choko-core-library.lib.sh": "choko-core-library.lib.sh",
    "opt/capcom/choko-core-matrix.lib.sh": "choko-core-matrix.lib.sh",
    "opt/capcom/choko-game-library.lib.sh": "choko-game-library.lib.sh",
    "opt/capcom/choko-game-library-menu.lib.sh": "choko-game-library-menu.lib.sh",
    "opt/capcom/choko-library-export.lib.sh": "choko-library-export.lib.sh",
    "opt/capcom/choko-usb-library.lib.sh": "choko-usb-library.lib.sh",
    "opt/capcom/choko-ui.lib.sh": "choko-ui.lib.sh",
    "opt/capcom/choko-list-switch.sh": "choko-list-switch.sh",
}
NATIVE_FILES = {
    "opt/capcom/cha-metadata/badges.so": "badges.so",
    "opt/capcom/core-router/router.so": "router.so",
    "opt/capcom/core-router/cps3-options.so": "cps3-options.so",
    "opt/capcom/core-router/memory-guard.so": "memory-guard.so",
    "opt/capcom/cha-perf.so": "perf.so",
    **{f"opt/capcom/{name}": name for name in (
        "cha-carousel-prefs.so", "cha-native-controls.so", "cha-online-guard.so",
        "cha-performance-overlay.so", "cha-quick-boot.so", "cha-system-hotkeys", "cha-clear-display", "portrait.so",
        "cha-list-mount", "cha-kms-handoff.so",
    )},
}
SYSTEM_BADGES = (
    "arcade-classic", "capcom", "cave", "console-classic", "cps3", "iremm72",
    "iremm82", "konami", "megadrive", "mitchell", "neogeo", "sega16",
)


def digest(data):
    return sha256(data).hexdigest()


def script(path):
    return path.read_bytes().replace(b"\r\n", b"\n")


def native_binary(path):
    data = path.read_bytes()
    # These byte strings are the version names held in the ELF dynamic string table.
    versions = {tuple(map(int, match.split(b".")))
                for match in re.findall(rb"(?<=\x00)GLIBC_([0-9]+\.[0-9]+(?:\.[0-9]+)?)(?=\x00)", data)}
    unsupported = [version for version in versions if version[:2] > (2, 28)]
    if unsupported:
        newest = ".".join(map(str, max(unsupported)))
        raise ValueError(f"{path.name} requires glibc {newest}; the CHA ships glibc 2.28")
    return data

def fel_patch_function(name, table, check_original=False):
    lines = [f"{name}() {{"]
    for line in (ROOT / "usb-check" / table).read_text().splitlines():
        offset, original, replacement = line.split()
        data = bytes.fromhex(replacement)
        address = int(offset)
        if not (8192 <= address and address + len(data) <= 32768):
            raise ValueError("FEL patch lies outside the first-stage loader")
        if original != "zeros" and len(bytes.fromhex(original)) != len(data):
            raise ValueError("FEL patch length mismatch")
        if check_original:
            expected = bytes(len(data)) if original == "zeros" else bytes.fromhex(original)
            original_octal = "".join(f"\\0{byte:03o}" for byte in expected)
            lines.append(f"    dd if=\"$1\" of=\"$2\" bs=1 skip={address} count={len(data)} 2>/dev/null || return 1")
            lines.append(f"    printf '%b' '{original_octal}' | cmp -s - \"$2\" || return 1")
        octal = "".join(f"\\0{byte:03o}" for byte in data)
        lines.append(f"    printf '%b' '{octal}' | dd of=\"$1\" bs=1 seek={address} conv=notrunc 2>/dev/null || return 1")
    return ("\n".join([*lines, "}"]) + "\n").encode()


def base_payload(base):
    payload = {}
    with tarfile.open(base / "hackinstall.tar.gz", "r:gz") as archive:
        for info in archive:
            if info.isdir() or info.name in {"etc/shadow", "root/.profile"}:
                continue
            if not info.isfile() or info.name.startswith("/") or ".." in info.name.split("/"):
                raise ValueError(f"Unexpected upstream archive entry: {info.name}")
            payload[info.name] = ("base", info.mode & 0o777, archive.extractfile(info).read())
    return payload


def community_payload(payload, native, xinput):
    def add(destination, contents, mode=0o644):
        payload[destination] = ("community", mode, contents)

    for destination, filename in SHELL_FILES.items():
        data = script(ROOT / "src/choko" / filename)
        if destination == "etc/init.d/S20usbcheck":
            data = data.replace(b'export CHOKOVERSION="13.3.0"', f'export CHOKOVERSION="{RELEASE_VERSION}"'.encode())
            data = data.replace(b' Choko Hack v$', b' CHA Community v$', 1)
        if filename == "cha-diagnose.sh":
            data = data.replace(b"/opt/capcom/sf3-test/perf.so", b"/opt/capcom/cha-perf.so")
            data = data.replace(b":/opt/capcom/cha-quick-boot.so\n",
                                b":/opt/capcom/cha-quick-boot.so:/opt/capcom/portrait.so\n")
        add(destination, data, 0o755)
    for filename, mode in (("build-on-cha.sh", 0o755), ("debian-armhf.tsv", 0o644),
                           ("save-nvram-on-unload.patch", 0o644)):
        add(f"opt/capcom/cps3-builder/{filename}", script(ROOT / "cores/cps3" / filename), mode)
    add("opt/capcom/core-builder.lib.sh", script(ROOT / "cores/core-builder.lib.sh"))
    add("opt/capcom/core-maintenance.sh", script(ROOT / "windows-manager/bridge/core-maintenance.sh"))
    add("opt/capcom/cha-usb-export-launcher.sh", script(ROOT / "windows-manager/assets/usb_exec.sh"), 0o755)
    for filename in ("build-on-cha.sh", "src/cha_video.h", "src/cha_stat.c", "LICENSE", "LICENSING.md"):
        add(f"opt/capcom/snes-builder/{filename}", script(ROOT / "cores/snes" / filename),
            0o755 if filename == "build-on-cha.sh" else 0o644)
    add("opt/capcom/cha-control-diagrams.txt", script(ROOT / "src/choko/cha-control-diagrams.txt"))
    for name in ("cha-list-icon.png", "cha-list-icon-over.png",
                 "cha-list-icon-gold.png", "cha-list-icon-gold-over.png"):
        data = (ROOT / "assets" / name).read_bytes()
        if (data[:16] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR"
                or struct.unpack_from(">II", data, 16) != (76, 84)):
            raise ValueError(f"Unexpected list icon format: {name}")
        add(f"opt/capcom/{name}", data)
    for name in ("ribbed.png", "classic.png", "modern.png"):
        data = (ROOT / "assets/portrait-bezels" / name).read_bytes()
        if (data[:16] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR"
                or struct.unpack_from(">II", data, 16) != (256, 512)):
            raise ValueError(f"Unexpected portrait bezel format: {name}")
        add(f"opt/capcom/cha-portrait/{name}", data)
    original_list = script(ROOT / "src/choko/cha-original-16.txt")
    if len(original_list.splitlines()) != 16:
        raise ValueError("Expected the original 16 CHA game entries")
    add("opt/capcom/cha-original-16.txt", original_list)
    for destination, filename in NATIVE_FILES.items():
        add(destination, native_binary(native / filename), 0o755)
    for name in SYSTEM_BADGES:
        filename = f"{name}.png"
        data = (ROOT / "assets/system-badges" / filename).read_bytes()
        if (data[:16] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR"
                or struct.unpack_from(">II", data, 16) != (273, 74)):
            raise ValueError(f"Unexpected system badge format: {filename}")
        payload[f"opt/capcom/cha-metadata/systems/{filename}"] = ("badge", 0o644, data)
    for destination in ("usr/sbin/cha-xinput", ".choko/xinput/raw_gadget.ko"):
        add(destination, (xinput / destination).read_bytes(), 0o755 if destination.startswith("usr/") else 0o644)
    add("opt/capcom/reboot-fel.sh", script(ROOT / "src/fel/reboot-fel.sh"), 0o755)
    add("opt/capcom/choko-boot-media.sh", script(ROOT / "src/fel/boot-media.sh"))
    add("opt/capcom/core-router/routes.conf.example", script(ROOT / "examples/routes.conf.example"))
    add("opt/capcom/core-router/effective-routes.awk", script(ROOT / "src/router/effective-routes.awk"))
    add(".choko/community-version", f"{RELEASE_VERSION}\n".encode())
    # Run the normal upstream first-boot configuration after installing all files.
    payload[".choko/runafterupdate"] = ("base", 0o644, b"")


def make_payload(payload):
    archive_bytes = BytesIO()
    with tarfile.open(fileobj=archive_bytes, mode="w:xz", preset=6, format=tarfile.USTAR_FORMAT) as archive:
        def add(name, contents, mode=0o644):
            info = tarfile.TarInfo(name)
            info.mode = mode
            info.size = len(contents)
            archive.addfile(info, BytesIO(contents))

        manifest = []
        for destination in sorted(payload, key=lambda name: (name == "etc/init.d/S20usbcheck", name)):
            phase, mode, contents = payload[destination]
            add(f"payload/{destination}", contents, mode)
            manifest.append(f"{phase}|{mode:o}|{digest(contents)}|{destination}\n")
        add("manifest", "".join(manifest).encode())
        add("legacy-settings.awk", script(ROOT / "usb-check/legacy-settings.awk"))
    return archive_bytes.getvalue()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upstream", type=Path, required=True, help="extracted Choko v13.3.0 full pack")
    parser.add_argument("--native", type=Path, required=True, help="output from tools/build-native.sh")
    parser.add_argument("--xinput", type=Path, required=True, help="output from tools/build-xinput.sh")
    parser.add_argument("--storage", type=Path, help="ARM maintenance boot files from tools/build-storage.py")
    parser.add_argument("--factory-tools", type=Path,
                        help="static ARM tools for the combined factory install")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    base = args.upstream / "FILES_TO_COPY_TO_CHA_DRIVE"
    for filename, expected in BASE_FILES.items():
        if digest((base / filename).read_bytes()) != expected:
            raise ValueError(f"Unexpected upstream v13.3.0 file: {filename}")
    payload = base_payload(base)
    community_payload(payload, args.native, args.xinput)
    archive = make_payload(payload)
    shared = f"#!/bin/sh\nPAYLOAD_SHA256={digest(archive)}\nCHA_RELEASE={RELEASE_VERSION}\n".encode()
    shared += script(ROOT / "installer/apply.sh") + b"\n"
    menu = script(ROOT / "installer/menu.sh") + b"\n"
    first_files = {name: (base / name).read_bytes() for name in ("boot.scr", "uInitrd-CHA_MOD")}
    first_files["hackinstall.sh"] = shared + script(ROOT / "installer/first.sh")
    fel = (script(ROOT / "src/fel/boot-media.sh") + b"\n" +
           fel_patch_function("fel_patch_bytes", "fel-spl-delta.tsv") +
           fel_patch_function("fel_patch_bytes_2021", "fel-spl-delta-2021.tsv", check_original=True) +
           script(ROOT / "installer/fel.sh") + b"\n")
    if args.factory_tools:
        builder = runpy.run_path(str(ROOT / "tools/build-storage.py"))
        command = builder["BOOT_SCRIPT"].replace(b"cha-resize-initrd", b"cha-factory-initrd")
        startup = shared + fel + menu + script(ROOT / "src/storage/factory-init.sh")
        binaries = {name: args.factory_tools / name
                    for name in ("busybox", "e2fsck", "resize2fs", "grow-root-partition", "installer-joystick")}
        applets = ("sh mount umount cat sleep sync reboot poweroff cp cmp mv rm mkdir "
                   "dd wc sha256sum tr grep awk mktemp df chmod xz tar date").split()
        original_boot = (args.factory_tools / "original.boot.scr").read_bytes()
        if digest(original_boot) != "f8c79d067c9f53143096e7ab6f5b179402dcc9637c5dc1d5733a8ea3c02959e6":
            raise ValueError("Unexpected December 2021 factory boot script")
        first_files = {
            "boot.scr": builder["image"](struct.pack(">II", len(command), 0) + command, b"CHA v14 factory setup", 6),
            "cha-factory-initrd": builder["ramdisk_for"](
                startup, binaries, applets, [("factory.boot.scr", original_boot)]),
        }
    storage_files = {}
    storage_checks = b""
    if args.storage:
        storage_files = {name: (args.storage / name).read_bytes()
                         for name in ("cha-resize.scr", "cha-resize-initrd")}
        storage_checks = (f"STORAGE_SCRIPT_SHA256={digest(storage_files['cha-resize.scr'])}\n"
                          f"STORAGE_INITRD_SHA256={digest(storage_files['cha-resize-initrd'])}\n").encode()
    upgrade = (shared + fel + menu +
               storage_checks + script(ROOT / "installer/storage.sh") + b"\n" +
               script(ROOT / "installer/refresh.sh") + b"\n" +
               script(ROOT / "installer/usb.sh"))
    # Reserve actual firmware files and 32 KiB for FAT structures and rounding.
    on_boot = 4598893 + len(archive) + sum(map(len, first_files.values()))
    if on_boot + 32768 > 10485760:
        raise ValueError(f"First-install payload exceeds the 10 MiB boot budget ({on_boot} bytes). "
                         "Use --factory-tools to select the compact factory installer.")

    with ZipFile(args.output, "x", compression=ZIP_DEFLATED) as pack:
        def add_file(path, contents, executable=False):
            info = ZipInfo(path)
            info.create_system = 3
            info.external_attr = (0o100755 if executable else 0o100644) << 16
            pack.writestr(info, contents, compress_type=ZIP_DEFLATED)

        for name, contents in first_files.items():
            add_file(f"FILES_TO_COPY_TO_CHA_DRIVE/{name}", contents, name == "hackinstall.sh")
        add_file("FILES_TO_COPY_TO_CHA_DRIVE/hackinstall.tar.xz", archive)
        add_file("CHA_MOD/usb_exec.sh", upgrade, True)
        add_file("CHA_MOD/hackinstall.tar.xz", archive)
        for name, contents in storage_files.items():
            add_file(f"CHA_MOD/{name}", contents)
        instructions = "FACTORY-ALL-IN-ONE.md" if args.factory_tools else "INSTRUCTIONS.md"
        add_file("00 - Instructions.md", script(ROOT / "installer" / instructions))
        if args.factory_tools:
            add_file("01 - USB Upgrade and Maintenance.md", script(ROOT / "installer/INSTRUCTIONS.md"))
        for name in ("FEATURES.md", "GAME-LISTS.md", "SHORTCUTS.md", "TAGGING.md", "XINPUT.md",
                     "THIRD-PARTY.md", "RELEASE-NOTES.md"):
            add_file(f"docs/{name}", script(ROOT / "docs" / name))
        add_file("cores/cps3/README.md", script(ROOT / "cores/cps3/README.md"))
        for filename in ("README.md", "BUILDING.md", "INSTALLING.md", "LICENSING.md"):
            add_file(f"cores/snes/{filename}", script(ROOT / "cores/snes" / filename))
        for name in ("FACTORY-ALL-IN-ONE.md", "INSTRUCTIONS.md"):
            add_file(f"installer/{name}", script(ROOT / "installer" / name))
        add_file("LICENSE.Choko", (args.upstream / "LICENSE").read_bytes())
        for item in sorted((args.upstream / "CHA_FEL_MODE").rglob("*")):
            if item.is_file() and item.suffix != ".img":
                add_file(item.relative_to(args.upstream).as_posix(), item.read_bytes(), item.suffix == ".sh")
    with ZipFile(args.output) as pack:
        assert pack.testzip() is None
        assert pack.read("CHA_MOD/hackinstall.tar.xz") == pack.read("FILES_TO_COPY_TO_CHA_DRIVE/hackinstall.tar.xz")
    print(f"Shared payload: {len(archive)} bytes; FAT files including stock kernel and DTB: {on_boot} bytes")
    print(f"SHA256: {digest(args.output.read_bytes())}  {args.output.name}")


if __name__ == "__main__":
    main()
