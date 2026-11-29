# Appended to the shared install and FEL functions by the release builder.
export PATH=/bin
mount -t devtmpfs none /dev || exit 1
mount -t proc proc /proc || exit 1
mount -t sysfs sys /sys || exit 1
exec >/dev/tty0 2>&1

work=/work
boot=/mnt/boot
root=/mnt/root
mkdir -p "$work" "$boot" "$root"
root_part=
for arg in $(cat /proc/cmdline); do
    case "$arg" in root=/dev/mmcblk*p2) root_part=${arg#root=};; esac
done
case "$root_part" in
    /dev/mmcblk[0-9]p2 | /dev/mmcblk[0-9][0-9]p2) ;;
    *) echo 'Cannot identify the CHA system disk.'; poweroff -f; exit 1;;
esac
disk=${root_part%p2}
boot_part=${disk}p1
sys=/sys/class/block/${disk##*/}

fail_install() {
    printf '\n%s\nThe install stopped. Leave the CHA powered and keep your PC backup.\n' "$1"
    sync
    while :; do sleep 60; done
}

copy_boot_file() {
    cp "$1" "$boot/.cha-v14.tmp" &&
        cmp -s "$1" "$boot/.cha-v14.tmp" &&
        mv -f "$boot/.cha-v14.tmp" "$2"
}

echo 'CHA Community v14 factory install'
for retry in 1 2 3 4 5 6 7 8 9 10; do
    [ -b "$boot_part" ] && [ -b "$root_part" ] && break
    sleep 1
done
[ "$(cat "$sys/device/type")" = MMC ] &&
    tr '\000' '\n' < /proc/device-tree/compatible | grep -qx allwinner,sun8i-h3 ||
    fail_install 'Unsupported internal storage or board.'
partition_size=$(grow-root-partition check "$disk") || fail_install 'Unrecognized factory partition layout.'
fel_read_prefix "$disk" "$work/before" || fail_install 'Cannot read the original bootloader.'
[ "$(fel_boot_hash "$work/before")" = "$fel_factory_stock" ] ||
    fail_install 'Unrecognized factory bootloader.'

mount -o ro -t vfat "$boot_part" "$boot" || fail_install 'Cannot open the boot partition.'
[ "$(digest "$boot/zImage")" = "$factory_kernel_sha" ] &&
    [ "$(digest "$boot/hackinstall.tar.xz")" = "$PAYLOAD_SHA256" ] ||
    fail_install 'The factory kernel or installer archive could not be verified.'
umount "$boot" || fail_install 'Could not release the boot partition.'
mount -o ro,noload -t ext4 "$root_part" "$root" || fail_install 'Cannot open the factory filesystem.'
[ "$(digest "$root/opt/capcom/capcom")" = "$frontend_sha" ] &&
    [ ! -e "$root/.choko" ] && [ ! -L "$root/.choko" ] ||
    fail_install 'The system is outside this factory install path.'
umount "$root" || fail_install 'Could not release the factory filesystem.'

check_root() {
    e2fsck -fp "$root_part"
    status=$?
    [ "$status" = 0 ] || [ "$status" = 1 ]
}

reader=/bin/installer-joystick
installer_timeout=30
if [ "$partition_size" = 1048576 ] && installer_expand_choice; then
    printf '\033[H\033[2J\n  Checking and expanding internal storage...\n'
    check_root && grow-root-partition grow "$disk" ||
        fail_install 'The Linux partition could not be prepared for expansion.'
    root_size="/sys/class/block/${root_part##*/}/size"
    for retry in 1 2 3 4 5 6 7 8 9 10; do
        [ -b "$root_part" ] && [ "$(cat "$root_size" 2>/dev/null)" = 7383040 ] && break
        sleep 1
    done
    [ -b "$root_part" ] && [ "$(cat "$root_size" 2>/dev/null)" = 7383040 ] &&
        resize2fs "$root_part" && check_root || fail_install 'Expansion did not complete.'
    echo 'Internal storage expanded.'
else
    printf '\033[H\033[2J\n  Keeping the current storage size.\n'
fi
mount -t ext4 "$root_part" "$root" && mount -t vfat "$boot_part" "$boot" ||
    fail_install 'Cannot mount the system.'

echo 'Installing Choko v14...'
run_install first "$root" "$boot" "$boot/hackinstall.tar.xz" ||
    fail_install 'Choko could not be installed.'
dtb=sun8i-h3-orangepi-pc.dtb
put_file "$boot/$dtb" "$root/.choko/$dtb.original" &&
    copy_boot_file "$root/.choko/$dtb" "$boot/$dtb" &&
    cmp -s "$root/.choko/$dtb" "$boot/$dtb" ||
    fail_install 'The USB device tree update could not be verified.'

# The CHA can boot Choko normally even if the optional loader write fails.
copy_boot_file /factory.boot.scr "$boot/boot.scr" &&
    cmp -s /factory.boot.scr "$boot/boot.scr" ||
    fail_install 'Could not restore the normal boot script.'
sync

echo 'Enabling Restart in FEL Mode...'
state="$root/.cha-v14-backup/fel"
mkdir "$state" &&
    fel_read_prefix "$disk" "$state/original" &&
    fel_stage_patch "$state/original" "$state/patched" ||
    fail_install 'The bootloader patch could not be staged.'
sync
if ! fel_write_spl "$disk" "$state/patched" "$work"; then
    if fel_write_spl "$disk" "$state/original" "$work"; then
        fail_install 'Bootloader readback failed. The original was restored.'
    fi
    fail_install 'Bootloader recovery is required. Use your PC backup and physical FEL.'
fi

rm -f "$boot/hackinstall.tar.xz" "$boot/cha-factory-initrd"
sync
umount "$boot" && umount "$root" || fail_install 'The partitions could not be unmounted.'
echo 'Choko v14 and Restart in FEL Mode are ready. Restarting.'
sleep 4
reboot -f
while :; do sleep 60; done
