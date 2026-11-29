"""Exercise the Windows-built recovery archive and its on-device protocol."""
import gzip
import hashlib
import pathlib
import shutil
import subprocess
import struct
import sys
import tempfile
import zlib


def unpack(path):
    image = path.read_bytes()
    header, compressed = bytearray(image[:64]), image[64:]
    magic, crc, _, size, _, _, payload_crc = struct.unpack_from(">7I", header)
    struct.pack_into(">I", header, 4, 0)
    assert magic == 0x27051956 and zlib.crc32(header) == crc
    assert size == len(compressed) and zlib.crc32(compressed) == payload_crc
    cpio = gzip.decompress(compressed)
    offset, entries = 0, {}
    while offset + 110 <= len(cpio):
        head = cpio[offset:offset + 110]
        assert head[:6] == b"070701"
        size, name_length = int(head[54:62], 16), int(head[94:102], 16)
        start = (offset + 110 + name_length + 3) & ~3
        name = cpio[offset + 110:offset + 109 + name_length].decode()
        entries[name] = cpio[start:start + size]
        if name == "TRAILER!!!":
            return entries
        offset = (start + size + 3) & ~3
    raise AssertionError("Missing CPIO trailer")


def test_mailbox(path, opening, arm):
    if "cha-manager/inbox.seed" not in opening:
        return
    directory = path / "mailbox"
    directory.mkdir()
    seed = opening["cha-manager/inbox.seed"]
    assert len(seed) == 2596 * 512
    assert struct.unpack_from("<II", seed, 454) == (2048, 145408)
    assert seed[1048576 + 43:1048576 + 54] == b"CHA_INBOX  "
    entry = 2564 * 512 + 32
    assert seed[entry:entry + 11] == b"MANAGER BIN"
    assert struct.unpack_from("<HI", seed, entry + 26) == (2, 68 * 1024 * 1024)
    (directory / "inbox.seed").write_bytes(seed)
    bb = directory / "busybox"
    bb.write_text(f'#!/bin/sh\nexec qemu-arm "{arm}" "$@"\n')
    bb.chmod(0o755)
    session = "a" * 32
    script = opening["cha-manager/mailbox.sh"].decode().replace("/cha-manager", str(directory))
    setup = f'B="{bb}"\nTOKEN={session}\n' + script
    subprocess.run(["sh", "-c", setup + "\nmailbox_create"], check=True, timeout=20)
    disk = directory / "inbox.img"
    with disk.open("r+b") as image:
        assert image.seek(0, 2) == 72 * 1024 * 1024
        image.seek(141859 * 512)
        assert image.read(32).decode() == session
        for owner, request, action, expected in [
            (session, "b" * 32, "fel", 0),
            ("c" * 32, "b" * 32, "fel", 1),
            (session, "x" * 32, "fel", 1),
            (session, "b" * 32, "write", 1),
        ]:
            image.seek(2596 * 512)
            header = f"CHA-INBOX-1\n{owner}\n{request}\n{action}\n".encode()
            image.write(header.ljust(512, b"\0"))
            image.flush()
            result = subprocess.run(["sh", "-c", setup + "\nmailbox_restart_requested"], timeout=20)
            assert result.returncode == expected


def run_protocol(path, script, maintenance):
    files = path / "manager"
    root = path / "internal"
    report = path / "report"
    sys = path / "sys"

    def write(name, content):
        output = path / name
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(content)
        return output

    fixture = {
        "sys/block/mmcblk2/device/type": "MMC",
        "sys/block/mmcblk2/device/cid": "a" * 32,
        "sys/block/mmcblk2/size": "7405568",
        "sys/block/mmcblk2/mmcblk2p1/start": "2048",
        "sys/block/mmcblk2/mmcblk2p2/start": "22528",
        "sys/block/mmcblk2/mmcblk2p2/size": "7383040",
        "sys/bus/platform/devices/sunxi_usb_udc/otg_role": "0",
        "sys/module/g_mass_storage/parameters/ro": "Y",
        "internal/.choko/community-version": "14.1.2\n",
        "internal/opt/capcom/assets/games.txt": "A 1 P 1989 strider.png strider.zip strider.ogg 0 Strider\n",
        "internal/opt/capcom/assets/games/strider.png": "Card preview",
        "internal/opt/capcom/assets/sounds/strider.ogg": "Music sample",
        "internal/usr/share/roms/strider.zip": "Stock ROM fixture",
        "internal/.choko/patches/test.so": "ELF\0retro_load_game\0retro_api_version\0",
        "internal/opt/capcom/choko-game-library.lib.sh":
            "cha_library_transaction()\ncha_library_view()\ncha_library_import()\n",
        "manager/request": "OPERATION=open\nTOKEN=open-test\n",
    }
    for key, value in fixture.items():
        write(key, value)
    write("manager/core-maintenance.sh", maintenance.replace("/cha-manager", str(files)))
    manager = write("manager/busybox", """#!/bin/sh
case "$1" in
    mount|umount|mknod|sync) exit 0 ;;
    dd)
        case " $* " in *' skip=1082 '*) printf '\\001\\000' ;; *) printf '\\000' ;; esac
        exit 0 ;;
esac
exec qemu-arm '@ARM@' "$@"
""".replace("@ARM@", str(path / "busybox-arm")))
    manager.chmod(0o755)
    script = script.replace("/sys/", str(sys) + "/").replace("/cha-manager", str(files))
    script = script.replace("/cha-boot", str(path / "boot"))
    script = script.replace("ROOT=/cha-internal", "ROOT=" + str(root)).replace("REPORT=/cha-report", "REPORT=" + str(report))
    start, end = script.index("hold()"), script.index("native_gadget()")
    script = script[:start] + "hold() { exit 0; }\n" + script[end:]
    script = script.replace("set -u", "modprobe() { return 0; }\nset -u")
    start, end = script.index("native_gadget()"), script.index("publish()")
    gadget = path / "result-gadget"
    script = script[:start] + f"""native_gadget() {{
    GADGET={gadget}
    UDC=fixture
    mkdir -p "$GADGET/strings/0x409"
}}
""" + script[end:]
    agent = write("agent.sh", script)

    subprocess.run(["sh", str(agent)], check=True, timeout=20)
    assert (report / "CHAINFO.TXT").read_text().startswith("open-test\nOK\n")
    previews = (report / "MEDIA.TSV").read_text().splitlines()
    for kind, value in (("art", "Card preview"), ("music", "Music sample")):
        preview_path = next(row.split("\t")[3] for row in previews if f"\t{kind}\t" in row)
        assert (report / preview_path).read_text() == value
    assert (report / "INSTALLED.TXT").read_text() == "test.so\n"
    assert "stock\tstrider.zip\trom\t" in (report / "DEPEND.TSV").read_text()
    assert not (root / ".choko/game-library/catalogue.tsv").exists()
    expected = (report / "DEVICE.TXT").read_text()
    edit = "L\tmain\tMain carousel\t-\nE\tmain\tstock\tstrider.zip\t-\tA 1 P 1989 strider.png strider.zip strider.ogg 0 Edited\n"
    update = write("manager/update", edit)
    filehash = subprocess.check_output(["sha256sum", str(update)], text=True).split()[0]
    payload = "Replacement art"
    digest = hashlib.sha256(payload.encode()).hexdigest()
    write(f"manager/blob/{digest}", payload)
    write("manager/assets", f"media\t{digest}\t{len(payload)}\t-\n")
    write("manager/request", f"OPERATION=save\nTOKEN=save-test\nPAYLOAD_HASH={filehash}\n")
    write("manager/expected", expected.replace("a" * 32, "b" * 32))
    subprocess.run(["sh", str(agent)], check=True, timeout=20)
    receipt = gadget / "strings/0x409/serialnumber"
    assert receipt.read_text() == "CHA-MGR-save-test-ERROR\n"
    assert not (root / ".choko/game-library/catalogue.tsv").exists()
    write("manager/expected", expected)
    write(f"manager/blob/{digest}", "Wrong")
    subprocess.run(["sh", str(agent)], check=True, timeout=20)
    assert receipt.read_text() == "CHA-MGR-save-test-ERROR\n"
    assert not (root / ".choko/game-library/catalogue.tsv").exists()
    write(f"manager/blob/{digest}", payload)
    subprocess.run(["sh", str(agent)], check=True, timeout=20)
    assert receipt.read_text() == "CHA-MGR-save-test-OK\n"
    assert (root / ".choko/game-library/catalogue.tsv").read_text() == edit
    assert (root / ".choko/game-library/media" / digest).read_text() == payload
    assert (root / ".choko/game-library/backups/windows-save-test/catalogue.was-absent").is_file()
    assert (root / "opt/capcom/assets/games.txt").read_text() == fixture["internal/opt/capcom/assets/games.txt"]
    subprocess.run(["sh", str(agent)], check=True, timeout=20)
    assert receipt.read_text() == "CHA-MGR-save-test-ERROR\n"

    # The current device default is filtered in the report and rejected again on save.
    write("internal/.choko/core-overrides/device-default", "device:protected.so\n")
    write("internal/.choko/patches/protected.so", fixture["internal/.choko/patches/test.so"])
    built_in = write("internal/usr/lib/libretro/fba_libretro.so", fixture["internal/.choko/patches/test.so"])
    routes = write("internal/.choko/core-overrides/main.tsv", "legacy.zip\ttest.so\nother.zip\tfactory\n")
    state = write("internal/.choko/game-library/catalogue.tsv", edit.replace("carousel\t-", "carousel\ttest.so")
                  .replace("strider.zip\t-\tA", "strider.zip\tdevice:test.so\tA"))
    launcher = write("internal/.choko/old-launcher.sh", "echo /.choko/patches/test.so\n")
    shutil.rmtree(report)
    write("manager/request", "OPERATION=open\nTOKEN=core-open\n")
    subprocess.run(["sh", str(agent)], check=True, timeout=20)
    assert (report / "CHAINFO.TXT").read_text().startswith("core-open\nOK\n")
    rows = (report / "COREOPS.TSV").read_text().splitlines()
    assert all(line.startswith("test.so\t") for line in rows)
    assert "test.so\tB\t.choko/old-launcher.sh" in rows

    def remove_core(name, rows):
        request = name + "\n" + "".join(x.split("\t", 1)[1] + "\n" for x in rows)
        request_hash = hashlib.sha256(request.encode()).hexdigest()
        write("manager/update", request)
        write("manager/expected", (report / "DEVICE.TXT").read_text())
        write("manager/request", f"OPERATION=save\nTOKEN=core-remove\nCORE_REMOVE=1\nPAYLOAD_HASH={request_hash}\n")
        subprocess.run(["sh", str(agent)], check=True, timeout=20)
        return receipt.read_text()

    assert remove_core("test.so", rows) == "CHA-MGR-core-remove-ERROR\n"
    assert remove_core("protected.so", rows) == "CHA-MGR-core-remove-ERROR\n"
    assert (root / ".choko/patches/test.so").exists()
    launcher.unlink()
    rows.remove("test.so\tB\t.choko/old-launcher.sh")
    # A changed binary is rejected even though the catalogue fingerprint is unchanged.
    core = write("internal/.choko/patches/test.so", "different")
    assert remove_core("test.so", rows) == "CHA-MGR-core-remove-ERROR\n"
    write("internal/.choko/patches/test.so", fixture["internal/.choko/patches/test.so"])
    assert remove_core("test.so", rows) == "CHA-MGR-core-remove-OK\n"
    assert not core.exists()
    assert state.read_text() == edit
    assert (root / ".choko/patches/protected.so").is_file()
    assert built_in.is_file() and routes.read_text() == "other.zip\tfactory\n"
    assert (root / ".choko/core-overrides/device-default").read_text() == "device:protected.so\n"
    assert not (root / ".choko/core-removal-backups").exists()

    default_file = root / ".choko/core-overrides/device-default"
    old = root / ".choko/patches/protected.so"
    binary = old.read_bytes()
    legacy = write("internal/.choko/Arcade.default-core", "device:protected.so\n")
    per_game = write("internal/.choko/Arcade.cores.tsv", "strider.zip\tprotected.so\nother.zip\tfactory\n")
    edit = edit.replace("carousel\t-", "carousel\tprotected.so").replace("strider.zip\t-\tA", "strider.zip\tdevice:protected.so\tA")
    state.write_text(edit)
    shutil.rmtree(report)
    write("manager/request", "OPERATION=open\nTOKEN=rename-open\n")
    subprocess.run(["sh", str(agent)], check=True, timeout=20)
    choices = (report / "COREREN.TSV").read_text().splitlines()
    assert choices and all(row.startswith("protected.so\t") for row in choices)
    assert not (report / "COREOPS.TSV").read_text()

    def rename_to(destination):
        request = "protected.so\n" + destination + "\n" + "".join(row.split("\t", 1)[1] + "\n" for row in choices)
        request_hash = hashlib.sha256(request.encode()).hexdigest()
        write("manager/update", request)
        write("manager/expected", (report / "DEVICE.TXT").read_text())
        write("manager/request", f"OPERATION=save\nTOKEN=core-rename\nCORE_RENAME=1\nPAYLOAD_HASH={request_hash}\n")
        subprocess.run(["sh", str(agent)], check=True, timeout=20)
        return receipt.read_text()

    occupied = write("internal/.choko/patches/new name.so", "occupied")
    assert rename_to("new name.so") == "CHA-MGR-core-rename-ERROR\n"
    assert old.is_file() and occupied.read_text() == "occupied"
    occupied.unlink()
    assert rename_to("new name.so") == "CHA-MGR-core-rename-OK\n"
    assert not old.exists() and occupied.read_bytes() == binary
    assert default_file.read_text() == "device:new name.so\n"
    assert legacy.read_text() == "device:new name.so\n"
    assert per_game.read_text() == "strider.zip\tnew name.so\nother.zip\tfactory\n"
    assert state.read_text() == edit.replace("protected.so", "new name.so")
    assert built_in.is_file()


if __name__ == "__main__":
    opening, saving = [unpack(pathlib.Path(arg)) for arg in sys.argv[1:]]
    assert b"OPERATION=open" in opening["cha-manager/request"] and "cha-manager/update" not in opening
    assert b"OPERATION=save" in saving["cha-manager/request"] and saving["cha-manager/update"] == b"fixture"
    assert "init" in saving and "cha-manager/CONFIGFS.KO" in saving and "cha-manager/report.img" not in saving
    disk = opening["cha-manager/report.img"]
    assert struct.unpack_from("<II", disk, 454) == (2048, 260096)
    assert disk[510:512] == b"\x55\xaa" and disk[1048576+43:1048576+54] == b"CHA_REPORT "
    script = opening["scripts/init-premount/mass_storage"].decode()
    maintenance = opening["cha-manager/core-maintenance.sh"].decode()
    assert saving["cha-manager/core-maintenance.sh"] == opening["cha-manager/core-maintenance.sh"]
    assert 'removable=1 ro=1' in script
    with tempfile.TemporaryDirectory() as temp:
        path = pathlib.Path(temp)
        arm = path / "busybox-arm"
        arm.write_bytes(opening["cha-manager/busybox"])
        arm.chmod(0o755)
        applets = set(subprocess.check_output(["qemu-arm", str(arm), "--list"], text=True).splitlines())
        required = {"mount", "umount", "od", "dd", "mknod", "sha256sum", "readlink", "cmp", "mktemp"}
        assert required <= applets, required - applets
        assert b"g_mass_storage" in script.encode()
        test_mailbox(path, opening, arm)
        run_protocol(path, script, maintenance)
    print("PASS: U-Boot headers, FAT16 report, ARM utilities, read-only snapshot, wrong-device rejection, verified save and core removal")
