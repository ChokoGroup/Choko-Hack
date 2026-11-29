#!/bin/sh
# This initramfs runs with the internal Linux filesystem unmounted.
export PATH=/bin
mount -t devtmpfs none /dev || exit 1
mount -t proc proc /proc || exit 1
mount -t sysfs sys /sys || exit 1

say() {
    printf '%s\n' "$*" >/dev/tty0
    printf '%s\n' "$*" >/dev/console
}

finish() {
    say "$1"
    sync
    sleep 5
    reboot -f
    while :; do sleep 60; done
}

root=
for arg in $(cat /proc/cmdline); do
    case "$arg" in root=/dev/mmcblk*p2) root=${arg#root=};; esac
done
case "$root" in
    /dev/mmcblk[0-9]p2 | /dev/mmcblk[0-9][0-9]p2) ;;
    *) finish 'Internal storage could not be identified.';;
esac
disk=${root%p2}
boot=${disk}p1
sys=/sys/class/block/${disk##*/}
for retry in 1 2 3 4 5 6 7 8 9 10; do
    [ -b "$boot" ] && [ -b "$root" ] && break
    sleep 1
done
[ "$(cat "$sys/device/type")" = MMC ] &&
    grow-root-partition check "$disk" >/dev/null ||
    finish 'The internal storage layout is unsupported.'

# Restore the ordinary boot path before touching the Linux partition. A retry
# can stage another maintenance boot if power is lost later.
mount -t vfat -o rw "$boot" /boot || finish 'Unable to access the boot partition.'
if [ ! -f /boot/cha-resize-original.scr ] ||
   ! cp /boot/cha-resize-original.scr /boot/cha-resize-restore.tmp ||
   ! cmp -s /boot/cha-resize-original.scr /boot/cha-resize-restore.tmp ||
   ! mv -f /boot/cha-resize-restore.tmp /boot/boot.scr; then
    finish 'Unable to restore the normal boot script.'
fi
sync
cmp -s /boot/cha-resize-original.scr /boot/boot.scr || finish 'Normal boot verification failed.'
rm -f /boot/cha-resize-original.scr /boot/cha-resize-initrd
sync
umount /boot || finish 'Could not unmount the boot partition.'

check_root() {
    /bin/e2fsck -f -p "$root"
    result=$?
    [ "$result" -eq 0 ] || [ "$result" -eq 1 ]
}

say 'Expanding internal storage. Keep the CHA powered.'
check_root || finish 'The Linux filesystem needs repair before expansion.'
grow-root-partition grow "$disk" || finish 'The partition table could not be updated.'
root_size="/sys/class/block/${root##*/}/size"
for retry in 1 2 3 4 5 6 7 8 9 10; do
    [ -b "$root" ] && [ "$(cat "$root_size" 2>/dev/null)" = 7383040 ] && break
    sleep 1
done
[ -b "$root" ] && [ "$(cat "$root_size" 2>/dev/null)" = 7383040 ] ||
    finish 'The new partition size could not be verified.'
/bin/resize2fs "$root" || finish 'Filesystem expansion could not complete. Keep your full backup for recovery.'
check_root || finish 'Filesystem verification did not complete.'
finish 'Internal storage expanded. Restarting.'
