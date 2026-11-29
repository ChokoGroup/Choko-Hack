#!/bin/sh
# Read the boot area of the disk used by the running CHA. Save text to USB only.
set -eu
export LC_ALL=C

report_prefix() {
    prefix=$1
    [ "$(wc -c < "$prefix")" -eq 1048576 ] || return 1
    digest=$(dd if="$prefix" bs=512 skip=16 count=2032 2>/dev/null | sha256sum) || return 1
    printf 'Installer boot-area SHA256 (8 KiB through 1 MiB): %s\n' "${digest%% *}"
    for sector in 16 256; do
        first_stage=$(dd if="$prefix" bs=512 skip="$sector" count=48 2>/dev/null | sha256sum) || return 1
        header=$(od -A n -t x1 -j "$((sector * 512 + 4))" -N 8 "$prefix" | tr -d ' \n')
        printf 'Sector %s loader header: %s\n' "$sector" "$header"
        printf 'Sector %s first 24 KiB SHA256: %s\n' "$sector" "${first_stage%% *}"
    done
    printf 'U-Boot version strings found on disk:\n'
    tr -c '\040-\176' '\n' < "$prefix" | awk '
        /^U-Boot [0-9]/ && !seen[$0]++ { print "  " substr($0, 1, 120); found=1 }
        END { if (!found) print "  None found" }
    '
}

finish() {
    printf '\n  %s\n  Press an action button or Coin to return.\n' "$1"
    if [ -x /usr/sbin/readjoysticks ]; then
        for phase in release press; do
            attempt=0
            while [ "$attempt" -lt 30 ]; do
                input=$(/usr/sbin/readjoysticks j1) || break
                case "$phase:$input" in
                    release:[0-7]) ;;
                    press:[0-7]|release:*) break;;
                esac
                attempt=$((attempt + 1))
            done
        done
    else
        sleep 5
    fi
    exit 202
}

location=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P) || exit 202
printf '\033[H\033[2J\n  CHA Bootloader Report\n'
case "$location" in /mnt/*) ;; *) finish 'Run this check from a USB drive.';; esac
df -P "$location" | awk 'END {exit !($1 ~ /^\/dev\/sd[a-z]+[0-9]*$/)}' ||
    finish 'Could not identify the USB drive for saving the report.'

work=$(mktemp -d /run/cha-bootloader-report.XXXXXX) ||
    finish 'Could not create a temporary report.'
trap 'rm -f "$work/prefix" "$work/report"; rmdir "$work"' EXIT

collect() {
    printf 'CHA bootloader report\n\n'
    root=$(awk '$5 == "/" {print $3; exit}' /proc/self/mountinfo)
    [ -n "$root" ] || return 1
    partition=$(readlink -f "/sys/dev/block/$root") || return 1
    [ -r "$partition/partition" ] || return 1
    disk=${partition%/*}
    name=${disk##*/}
    case "$name" in mmcblk[0-9]|mmcblk[0-9][0-9]) ;; *) return 1;; esac
    [ -b "/dev/$name" ] && [ -r "$disk/device/type" ] || return 1
    printf 'Running root: %s on %s (%s)\n' "${partition##*/}" "$name" "$(cat "$disk/device/type")"
    for start in "$disk"/"${name}"p*/start; do
        [ -r "$start" ] || continue
        part=${start%/*}
        printf '%s starts at sector %s\n' "${part##*/}" "$(cat "$start")"
    done
    boot=$(awk '$5 == "/boot" {print $3; exit}' /proc/self/mountinfo)
    if [ -n "$boot" ]; then
        boot_part=$(readlink -f "/sys/dev/block/$boot") || boot_part=
        printf 'Mounted /boot: %s\n' "${boot_part##*/}"
    fi
    dd if="/dev/$name" of="$work/prefix" bs=512 count=2048 2>/dev/null || return 1
    report_prefix "$work/prefix"
}

if ! collect > "$work/report" 2>&1; then
    printf '\nCould not read the boot area of the running MMC/SD installation.\n' >> "$work/report"
fi
# Refuse to overwrite an existing report. This also works when the CHA clock is unset.
number=1
while [ -e "$location/bootloader-report-$number.txt" ]; do number=$((number + 1)); done
filename=bootloader-report-$number.txt
if ! (set -C; cat "$work/report" > "$location/$filename"); then
    finish 'Could not save the report to USB.'
fi
sync
cat "$work/report"
finish "Saved $filename on USB."
