# Software FEL is verified before the USB updater activates v14.
fel_stock=f017d8b738c98f62ea5e4ffd5181cdc0ec0c03a69aa43bf88e8cedf457867f1b
fel_patched=2db95d01d6a5b9e0da1b472eea07554f6bc9ae047a7b1a42286e8f3e000017a5
fel_factory_stock=7382c6b4f15ed56c64cb53c7a3bcdc026e28fe2a59c0211c8c95bacffaec9b46
fel_factory_patched=093bcb59c1e2f2959dfcd6ecc5484db33a6986577a0266ff2dc772ba9e477e7d
fel_expanded_stock=b7031f1ecf6b84e472e69fc33658150b40a123e842b3b7b0c909f286fb22418c
fel_expanded_patched=bdb443ed594c3ea3d8ded4612704c0cbd860b65304d1173cf77aee687d64a296

fel_patched_digest() {
    case "$1" in
        "$fel_stock") printf '%s\n' "$fel_patched";;
        "$fel_factory_stock") printf '%s\n' "$fel_factory_patched";;
        "$fel_expanded_stock") printf '%s\n' "$fel_expanded_patched";;
        *) return 1;;
    esac
}

fel_locate() {
    [ -r /proc/device-tree/compatible ] || return 1
    tr '\000' '\n' </proc/device-tree/compatible | grep -qx allwinner,sun8i-h3 || return 1
    fel_root=$(awk '$5 == "/" {print $3; exit}' /proc/self/mountinfo)
    fel_boot=$(awk '$5 == "/boot" {print $3; exit}' /proc/self/mountinfo)
    [ -n "$fel_root" ] && [ -n "$fel_boot" ] || return 1
    fel_partition=$(readlink -f "/sys/dev/block/$fel_root") || return 1
    fel_boot_partition=$(readlink -f "/sys/dev/block/$fel_boot") || return 1
    fel_disk=${fel_partition%/*}
    fel_name=${fel_disk##*/}
    case "$fel_name" in mmcblk[0-9]|mmcblk[0-9][0-9]) ;; *) return 1;; esac
    [ "$fel_partition" = "$fel_disk/${fel_name}p2" ] &&
        [ "$fel_boot_partition" = "$fel_disk/${fel_name}p1" ] &&
        [ "$(cat "$fel_disk/device/type")" = MMC ] || return 1
    case "$(cat "$fel_boot_partition/start")" in 2048|4096) ;; *) return 1;; esac
    set -- "$fel_disk"/"${fel_name}"p*/start
    [ "$#" -eq 2 ] || return 1
    for fel_start in "$@"; do
        fel_sector=$(cat "$fel_start") || return 1
        case "$fel_sector" in ''|*[!0-9]*) return 1;; esac
        [ "$fel_sector" -ge 2048 ] || return 1
    done
    fel_device=/dev/$fel_name
    [ -b "$fel_device" ]
}

fel_read_prefix() {
    dd if="$1" of="$2" bs=512 count=2048 2>/dev/null &&
        [ "$(wc -c < "$2")" -eq 1048576 ]
}

fel_boot_hash() {
    [ "$(wc -c < "$1")" -eq 1048576 ] || return 1
    fel_hash=$(dd if="$1" bs=512 skip=16 count=2032 2>/dev/null | sha256sum) || return 1
    printf '%s\n' "${fel_hash%% *}"
}

fel_stage_patch() {
    fel_observed=$(fel_boot_hash "$1") || return 1
    fel_expected=$(fel_patched_digest "$fel_observed") || return 1
    cp "$1" "$2" || return 1
    case "$fel_observed" in
        "$fel_expanded_stock") fel_patch_bytes_2021 "$2" "$2.source-bytes" || return 1;;
        *)
            fel_patch_bytes "$2" || return 1
            if [ "$fel_observed" = "$fel_factory_stock" ]; then
                printf '%b' '\0265\0017\0147\0254' |
                    dd of="$2" bs=1 seek=8204 conv=notrunc 2>/dev/null || return 1
            fi;;
    esac
    [ "$(fel_boot_hash "$2")" = "$fel_expected" ]
}

# Operates on the boot prefix only. The caller must first resolve the live eMMC
# and save a verified off-device backup. Tests also use this on a regular file.
fel_write_spl() {
    fel_write_target=$1
    fel_write_prefix=$2
    fel_write_work=$3
    dd if="$fel_write_prefix" of="$fel_write_work/spl" bs=512 skip=16 count=48 2>/dev/null &&
        [ "$(wc -c < "$fel_write_work/spl")" -eq 24576 ] &&
        dd if="$fel_write_work/spl" of="$fel_write_target" bs=512 seek=16 count=48 conv=notrunc 2>/dev/null &&
        sync &&
        fel_read_prefix "$fel_write_target" "$fel_write_work/readback" &&
        cmp -s "$fel_write_prefix" "$fel_write_work/readback"
}

fel_off_device_folder() {
    # Choko mounts user USB volumes under /mnt. Confirm this installer is on a
    # mounted /dev/sd disk rather than an internal copy of CHA_MOD.
    case "$folder" in /mnt/*) ;; *) return 1;; esac
    df -P "$folder" | awk 'END {exit !($1 ~ /^\/dev\/sd[a-z]+[0-9]*$/)}'
}

fel_preflight() (
    fel_locate && fel_off_device_folder || {
        echo 'FEL setup requires supported internal storage and a backup USB stick.'
        return 1
    }
    fel_work=$(mktemp -d /tmp/cha-fel.XXXXXX) || return 1
    trap 'rm -rf "$fel_work"' EXIT
    fel_read_prefix "$fel_device" "$fel_work/original" || return 1
    case "$(fel_boot_hash "$fel_work/original")" in
        "$fel_stock"|"$fel_factory_stock"|"$fel_expanded_stock"|"$fel_patched"|"$fel_factory_patched"|"$fel_expanded_patched") ;;
        *) echo 'The bootloader does not match a supported FEL layout.'; return 1;;
    esac
)

fel_is_ready() (
    fel_locate || return 1
    fel_work=$(mktemp -d /tmp/cha-fel.XXXXXX) || return 1
    trap 'rm -rf "$fel_work"' EXIT
    fel_read_prefix "$fel_device" "$fel_work/current" || return 1
    case "$(fel_boot_hash "$fel_work/current")" in
        "$fel_patched"|"$fel_factory_patched"|"$fel_expanded_patched") return 0;;
        *) return 1;;
    esac
)

fel_enable() (
    fel_backup=${1:-/.cha-v14-backup}
    fel_state="$fel_backup/fel"
    case "$(cat "$fel_backup/status" 2>/dev/null)" in
        installed|preparing) ;;
        *) return 1;;
    esac
    fel_locate && fel_off_device_folder || return 1
    fel_work=$(mktemp -d /tmp/cha-fel.XXXXXX) || return 1
    fel_pending=
    trap 'rm -rf "$fel_work"; if [ -n "$fel_pending" ]; then rm -rf "$fel_pending"; fi' EXIT
    fel_read_prefix "$fel_device" "$fel_work/original" || return 1
    case "$(fel_boot_hash "$fel_work/original")" in
        "$fel_patched"|"$fel_factory_patched"|"$fel_expanded_patched") echo 'Restart in FEL Mode is already available.'; return 0;;
        "$fel_stock"|"$fel_factory_stock"|"$fel_expanded_stock") ;;
        *) echo 'Bootloader differs from the supported layout.'; return 1;;
    esac
    fel_stage_patch "$fel_work/original" "$fel_work/patched" || return 1
    [ ! -e "$fel_state" ] && [ ! -L "$fel_state" ] || return 1
    fel_usb_backup=$(mktemp -d "$folder/CHA-FEL-Backup.XXXXXX") || return 1
    cp "$fel_work/original" "$fel_usb_backup/original-boot-prefix.bin" &&
        cp "$fel_work/patched" "$fel_usb_backup/patched-boot-prefix.bin" &&
        (cd "$fel_usb_backup" && sha256sum ./*.bin > SHA256SUMS.txt) &&
        sync &&
        cmp -s "$fel_work/original" "$fel_usb_backup/original-boot-prefix.bin" &&
        cmp -s "$fel_work/patched" "$fel_usb_backup/patched-boot-prefix.bin" || return 1
    fel_pending=$(mktemp -d "$fel_backup/.fel-stage.XXXXXX") || return 1
    cp "$fel_work/original" "$fel_pending/original" &&
        cp "$fel_work/patched" "$fel_pending/patched" &&
        sync &&
        cmp -s "$fel_work/original" "$fel_pending/original" &&
        cmp -s "$fel_work/patched" "$fel_pending/patched" || return 1
    fel_read_prefix "$fel_device" "$fel_work/current" &&
        cmp -s "$fel_work/original" "$fel_work/current" || return 1
    mv "$fel_pending" "$fel_state" || return 1
    fel_pending=
    sync
    if ! fel_write_spl "$fel_device" "$fel_work/patched" "$fel_work"; then
        if fel_write_spl "$fel_device" "$fel_work/original" "$fel_work"; then
            echo 'FEL verification failed. The original bootloader was restored.'
            return 1
        fi
        echo "Original loader readback failed. Keep the USB backup: $fel_usb_backup" >&2
        return 2
    fi
    echo "Restart in FEL Mode enabled. USB backup: $fel_usb_backup"
)

fel_undo() (
    fel_state="${1:-/.cha-v14-backup}/fel"
    [ -e "$fel_state" ] || return 0
    [ ! -L "$fel_state" ] && fel_locate || return 1
    fel_work=$(mktemp -d /tmp/cha-fel.XXXXXX) || return 1
    trap 'rm -rf "$fel_work"' EXIT
    fel_original_hash=$(fel_boot_hash "$fel_state/original") &&
        fel_expected=$(fel_patched_digest "$fel_original_hash") &&
        [ "$(fel_boot_hash "$fel_state/patched")" = "$fel_expected" ] &&
        fel_read_prefix "$fel_device" "$fel_work/current" || return 1
    case "$(fel_boot_hash "$fel_work/current")" in
        "$fel_original_hash") return 0;;
        "$fel_expected") ;;
        *) return 1;;
    esac
    # Retain the live partition table, which may have changed during expansion.
    cp "$fel_work/current" "$fel_work/restored" &&
        dd if="$fel_state/original" of="$fel_work/restored" bs=512 skip=16 seek=16 count=48 conv=notrunc 2>/dev/null &&
        [ "$(fel_boot_hash "$fel_work/restored")" = "$fel_original_hash" ] || return 1
    if ! fel_write_spl "$fel_device" "$fel_work/restored" "$fel_work"; then
        if fel_write_spl "$fel_device" "$fel_work/current" "$fel_work"; then
            echo 'Undo verification failed. The patched loader was restored.'
            return 1
        fi
        return 2
    fi
    echo 'Original bootloader restored.'
)
