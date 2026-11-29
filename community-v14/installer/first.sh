# The existing Choko initramfs mounts Linux at /mnt and FAT at /mnt2.
boot=/mnt2
root=/mnt
grep -qs ' /mnt ' /proc/mounts && grep -qs ' /mnt2 ' /proc/mounts || exit 1
run_install first "$root" "$boot" "$boot/hackinstall.tar.xz" || exit 1
cp "$root/.choko/original.boot.scr" "$boot/boot.scr.v14-new" &&
    cmp -s "$root/.choko/original.boot.scr" "$boot/boot.scr.v14-new" &&
    mv -f "$boot/boot.scr.v14-new" "$boot/boot.scr" || exit 1
sync
rm -f "$boot/hackinstall.tar.xz"
sync
exit 0
