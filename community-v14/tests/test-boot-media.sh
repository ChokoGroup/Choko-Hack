#!/bin/sh
set -eu
repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo/src/fel/boot-media.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sys="$work/sys"
mkdir -p "$sys/dev/block"
for spec in 'mmcblk0 SD 179:1 179:2' 'mmcblk1 MMC 179:9 179:10'; do
    set -- $spec
    mkdir -p "$sys/devices/$1/device" "$sys/devices/$1/${1}p1" "$sys/devices/$1/${1}p2"
    printf '%s\n' "$2" > "$sys/devices/$1/device/type"
    ln -s "../../devices/$1/${1}p1" "$sys/dev/block/$3"
    ln -s "../../devices/$1/${1}p2" "$sys/dev/block/$4"
done

mounts="$work/mountinfo"
cat > "$mounts" <<'EOF'
21 0 179:2 / / rw - ext4 /dev/root rw
22 21 179:1 / /boot rw - vfat /dev/alias rw
EOF
cha_boot_matches_root "$mounts" "$sys"
[ "$cha_media:$cha_disk_device:$cha_boot_device" = SD:/dev/mmcblk0:/dev/mmcblk0p1 ]
sed -i 's/179:1 /179:9 /' "$mounts"
if cha_boot_matches_root "$mounts" "$sys"; then exit 1; fi
cha_find_root_media "$mounts" "$sys"
[ "$cha_boot_device" = /dev/mmcblk0p1 ]
sed -i 's/179:2 /179:10 /' "$mounts"
cha_boot_matches_root "$mounts" "$sys"
[ "$cha_media:$cha_disk_device" = MMC:/dev/mmcblk1 ]
sed -n '2p' "$mounts" >> "$work/duplicate"
cat "$work/duplicate" >> "$mounts"
if cha_boot_matches_root "$mounts" "$sys"; then exit 1; fi
sed -i '2,3d' "$mounts"
if cha_boot_matches_root "$mounts" "$sys"; then exit 1; fi
echo 'PASS SD and eMMC selection, mismatched boot, and ambiguous boot mounts'

truncate -s 132096 "$work/card"
if cha_sd_may_boot "$work/card"; then exit 1; fi
for offset in 8196 131076; do
    cp "$work/card" "$work/bootable"
    printf eGON.BT0 | dd of="$work/bootable" bs=1 seek="$offset" conv=notrunc 2>/dev/null
    cha_sd_may_boot "$work/bootable"
done
cha_sd_may_boot "$work/unreadable"
echo 'PASS SD loader detection at both BootROM offsets'
