#!/bin/sh
# Test the exact functions embedded in the built USB launcher.
set -eu
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
python3 -m zipfile -e "$1" "$work/pack"
sed '/^folder=/,$d' "$work/pack/CHA_MOD/usb_exec.sh" > "$work/functions"
. "$work/functions"

fel_stage_patch "$2" "$work/prepared"
cmp "$work/prepared" "$3"
if fel_stage_patch "$3" "$work/duplicate"; then exit 1; fi
cp "$2" "$work/unknown"
printf 'x' | dd of="$work/unknown" bs=1 seek=27000 conv=notrunc 2>/dev/null
if fel_stage_patch "$work/unknown" "$work/rejected"; then exit 1; fi

cat "$2" > "$work/mock-device"
printf 'Following partition remains intact.\n' >> "$work/mock-device"
fel_write_spl "$work/mock-device" "$work/prepared" "$work"
fel_read_prefix "$work/mock-device" "$work/live"
cmp "$work/live" "$3"
test "$(tail -c +1048577 "$work/mock-device")" = 'Following partition remains intact.'
fel_write_spl "$work/mock-device" "$2" "$work"
fel_read_prefix "$work/mock-device" "$work/live"
cmp "$work/live" "$2"
test "$(tail -c +1048577 "$work/mock-device")" = 'Following partition remains intact.'
echo 'PASS exact stock-to-patched match, rejection gates, write readback, untouched partition, and original loader restoration'

# Use the real preparation and write routines with a disposable disk copy.
folder="$work/pack/CHA_MOD"
mkdir "$work/backup" "$work/fake-mmc" "$work/fake-boot" "$work/fake-root"
printf '%s\n' preparing > "$work/backup/status"
fel_locate() {
    fel_device="$work/mock-device"
    fel_disk="$work/fake-mmc"
    fel_boot_partition="$work/fake-boot"
    fel_partition="$work/fake-root"
}
fel_off_device_folder() { return 0; }
fel_preflight
fel_enable "$work/backup"
fel_read_prefix "$work/mock-device" "$work/live"
cmp "$work/live" "$3"
fel_enable "$work/backup"

if [ -n "${STORAGE_INITRD_SHA256:-}" ]; then
    printf '%s\n' 7405568 > "$work/fake-mmc/size"
    printf '%s\n' 20480 > "$work/fake-boot/size"
    printf '%s\n' 22528 > "$work/fake-root/start"
    printf '%s\n' 1048576 > "$work/fake-root/size"
    storage_available
    printf '%s\n' 7383040 > "$work/fake-root/size"
    if storage_available; then
        echo 'Expansion was offered on an expanded disk.' >&2
        exit 1
    fi
fi
cp "$2" "$work/original-with-new-mbr"
for target in "$work/mock-device" "$work/original-with-new-mbr"; do
    printf '\001\002\003\004' | dd of="$target" bs=1 seek=474 conv=notrunc 2>/dev/null
done
fel_undo "$work/backup"
fel_read_prefix "$work/mock-device" "$work/live"
cmp "$work/live" "$work/original-with-new-mbr"
echo 'PASS mandatory FEL write with USB backup, storage option gating, and undo with a changed partition table'
