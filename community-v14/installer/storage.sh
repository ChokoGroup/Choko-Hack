# Check whether the user can choose expansion before the upgrade patches FEL.
storage_layout_available() (
    [ -n "${STORAGE_INITRD_SHA256:-}" ] && fel_locate && fel_off_device_folder || return 1
    [ "$(cat "$fel_disk/size")" = 7405568 ] &&
        [ "$(cat "$fel_boot_partition/size")" = 20480 ] &&
        [ "$(cat "$fel_partition/start")" = 22528 ] &&
        [ "$(cat "$fel_partition/size")" = 1048576 ] || return 1
    [ "$(digest "$folder/cha-resize.scr")" = "$STORAGE_SCRIPT_SHA256" ] &&
        [ "$(digest "$folder/cha-resize-initrd")" = "$STORAGE_INITRD_SHA256" ]
)

storage_available() {
    storage_layout_available && fel_is_ready
}

storage_stage() (
    storage_available && fel_locate || return 1
    [ -f /boot/boot.scr ] && [ ! -e /boot/cha-resize-original.scr ] &&
        [ ! -e /boot/cha-resize-initrd ] || return 1
    storage_backup=$(mktemp -d "$folder/CHA-Storage-Backup.XXXXXX") || return 1
    fel_read_prefix "$fel_device" "$storage_backup/boot-prefix.bin" &&
        cp /boot/boot.scr "$storage_backup/boot.scr" &&
        (cd "$storage_backup" && sha256sum boot-prefix.bin boot.scr > SHA256SUMS.txt) &&
        sync &&
        cmp -s /boot/boot.scr "$storage_backup/boot.scr" || return 1

    storage_remount=no
    if awk '$2 == "/boot" && $4 ~ /^ro(,|$)/ {found=1} END {exit !found}' /proc/mounts; then
        mount -o remount,rw /boot || return 1
        storage_remount=yes
    fi
    trap 'if [ "$storage_remount" = yes ]; then mount -o remount,ro /boot; fi' EXIT
    if ! put_file "$storage_backup/boot.scr" /boot/cha-resize-original.scr ||
       ! put_file "$folder/cha-resize-initrd" /boot/cha-resize-initrd ||
       ! cmp -s /boot/cha-resize-original.scr "$storage_backup/boot.scr" ||
       [ "$(digest /boot/cha-resize-initrd)" != "$STORAGE_INITRD_SHA256" ]; then
        rm -f /boot/cha-resize-original.scr /boot/cha-resize-initrd
        sync
        return 1
    fi
    sync
    if ! put_file "$folder/cha-resize.scr" /boot/boot.scr; then
        rm -f /boot/cha-resize-original.scr /boot/cha-resize-initrd
        sync
        return 1
    fi
    sync
    printf 'Storage maintenance scheduled. Recovery files saved to %s.\n' "$storage_backup"
)
