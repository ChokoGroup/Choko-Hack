#!/bin/sh
# Deliberately read-only. Identify the eMMC that backs the running root.
set -eu
folder=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

stop() { printf '%s\n' "  Reboot into FEL: $*"; exit 1; }

[ -r /proc/device-tree/compatible ] || stop 'board could not be identified.'
case "$(tr '\000' '\n' </proc/device-tree/compatible)" in
    *allwinner,sun8i-h3*) ;;
    *) stop 'this board is outside the H3 pilot.';;
esac
root_dev=$(awk '$5 == "/" {print $3; exit}' /proc/self/mountinfo)
case "$root_dev" in
    ''|*[!0-9:]*) stop 'could not identify internal root storage.';;
esac
part=$(readlink -f "/sys/dev/block/$root_dev") || stop 'could not resolve internal root storage.'
[ -r "$part/partition" ] || stop 'the root filesystem is outside the expected partition layout.'
disk=${part%/*}
name=${disk##*/}
case "$name" in
    mmcblk[0-9]|mmcblk[0-9][0-9]) ;;
    *) stop 'root storage is outside the expected layout.';;
esac
[ -r "$disk/device/type" ] && [ "$(cat "$disk/device/type")" = MMC ] ||
    stop 'the current installation is not running from eMMC.'
[ -b "/dev/$name" ] || stop 'the internal storage device is unavailable.'

for start_file in "$disk"/"${name}"p*/start; do
    [ -r "$start_file" ] || stop 'partition geometry is unavailable.'
    start=$(cat "$start_file")
    case "$start" in
        ''|*[!0-9]*) stop 'partition geometry is invalid.';;
    esac
    [ "$start" -ge 2048 ] || stop 'a partition overlaps the boot area.'
done

# Skip the MBR and disk ID. Include the rest of the first MiB to cover the
# first-stage loader, later boot code, and any alternate loader at 128 KiB.
observed=$(dd if="/dev/$name" bs=512 skip=16 count=2032 2>/dev/null | sha256sum)
observed=${observed%% *}
stock=$(awk '$1 == "stock" {print $2}' "$folder/fel-layout.tsv")
patched=$(awk '$1 == "patched" {print $2}' "$folder/fel-layout.tsv")
case "$observed" in
    "$stock") printf '%s\n' '  Reboot into FEL: matching stock loader. Pilot patch available.';;
    "$patched") printf '%s\n' '  Reboot into FEL: known patched loader already present.';;
    *) stop 'boot area differs from the verified layout.';;
esac
