#!/bin/sh
# Run only after the Helper confirmation. Return success to request a normal reboot.
busybox=/.choko/busybox
. /opt/capcom/choko-boot-media.sh
address=0x01f00104
magic=0xb0010fe1
expected=66049697c7d572b78664f49c10e99a472e02c26c15d34eb5c4f5d0d91905f0ed
factory_expected=a1114b2408277da90958a43e38ee9fbbda2e9decdf64b603e8cb0cf33c160ae9
expanded_expected=27babf01cf69bc432aa5c672a9f3d2d03c55000938402aa22f46f517f60961b0

case "$(tr '\000' '\n' </proc/device-tree/compatible)" in
    *allwinner,sun8i-h3*) ;;
    *) echo 'FEL is unavailable on this board.'; exit 1 ;;
esac
if ! cha_boot_matches_root; then
    echo 'Unable to match /boot to the running system.'
    exit 1
fi
if [ "$cha_media" = SD ]; then
    echo 'Software FEL is unavailable while running from this SD card.'
    exit 1
fi
# A bootable SD can run its own SPL even if Linux is mounted from eMMC.
for type in /sys/block/mmcblk*/device/type; do
    [ -r "$type" ] && [ "$(cat "$type")" = SD ] || continue
    node=${type#/sys/block/}
    node=${node%%/*}
    if cha_sd_may_boot "/dev/$node"; then
        echo 'Remove the SD card before restarting the eMMC in FEL mode.'
        exit 1
    fi
done
hash=$(dd if="$cha_disk_device" bs=512 skip=16 count=48 2>/dev/null | sha256sum)
case "${hash%% *}" in
    "$expected"|"$factory_expected"|"$expanded_expected") ;;
    *) echo 'Unable to verify the FEL bootloader on the running disk.'; exit 1;;
esac
if ! value=$("$busybox" devmem "$address" 32 2>/dev/null); then
    echo 'Unable to read the FEL reboot flag.'
    exit 1
fi
if [ "$value" != 0x00000000 ]; then
    echo 'The FEL reboot flag is already in use.'
    exit 1
fi
if "$busybox" devmem "$address" 32 "$magic" 2>/dev/null; then
    value=$("$busybox" devmem "$address" 32 2>/dev/null) || value=
    case "$value" in
        0xB0010FE1|"$magic")
            if touch /run/cha-fel-reboot; then
                sync
                exit 0
            fi
            ;;
    esac
fi
"$busybox" devmem "$address" 32 0 >/dev/null 2>&1
echo 'Unable to set and verify the FEL reboot flag.'
exit 1
