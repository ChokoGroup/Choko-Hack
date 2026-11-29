#!/bin/sh
# Resolve the mounted system without depending on Linux MMC numbering.
cha_mount_device() {
    awk -v target="$1" '
        $5 == target { count++; if ($4 == "/") device = $3 }
        END { if (count != 1 || device !~ /^[0-9]+:[0-9]+$/) exit 1; print device }
    ' "${2:-/proc/self/mountinfo}"
}

cha_find_root_media() {
    cha_root_id=$(cha_mount_device / "${1:-/proc/self/mountinfo}") || return 1
    cha_root_partition=$(readlink -f "${2:-/sys}/dev/block/$cha_root_id") || return 1
    cha_disk=${cha_root_partition%/*}
    cha_disk_name=${cha_disk##*/}
    case "$cha_disk_name" in mmcblk[0-9]|mmcblk[0-9][0-9]) ;; *) return 1;; esac
    [ "$cha_root_partition" = "$cha_disk/${cha_disk_name}p2" ] || return 1
    cha_boot_partition="$cha_disk/${cha_disk_name}p1"
    [ -d "$cha_boot_partition" ] || return 1
    cha_media=$(cat "$cha_disk/device/type") || return 1
    case "$cha_media" in SD|MMC) ;; *) return 1;; esac
    cha_disk_device="/dev/$cha_disk_name"
    cha_boot_device="${cha_disk_device}p1"
}

cha_boot_matches_root() {
    cha_find_root_media "${1:-/proc/self/mountinfo}" "${2:-/sys}" || return 1
    cha_boot_id=$(cha_mount_device /boot "${1:-/proc/self/mountinfo}") || return 1
    [ "$(readlink -f "${2:-/sys}/dev/block/$cha_boot_id")" = "$cha_boot_partition" ]
}

# Refuse FEL when an SD card may take precedence after reset.
cha_sd_may_boot() (
    for sector in 16 256; do
        header=$(dd if="$1" bs=512 skip="$sector" count=1 2>/dev/null |
            od -An -v -N 12 -tx1 | tr -d ' \n')
        [ "${#header}" -eq 24 ] || return 0
        case "$header" in
            ????????65474f4e2e425430|544f43302e474c48*) return 0;;
        esac
    done
    return 1
)
