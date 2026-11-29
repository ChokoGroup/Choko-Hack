folder=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || exit 202
reader=${reader:-/usr/sbin/readjoysticks}
[ -x "$reader" ] || exit 202

wait_button() {
    while :; do
        case "$("$reader" j1)" in 0|1|2|3|4|5) return 0;; esac
    done
}

schedule_storage() {
    printf '\033[H\033[2J\n  Preparing storage expansion...\n\n'
    if storage_stage; then
        storage_staged=yes
    else
        echo '  Storage expansion could not be scheduled. Press an action button.'
        wait_button
    fi
}

restart_installer() {
    touch /tmp/donotruncapcom
    if [ "$storage_staged" = yes ]; then
        printf '\n  Restarting to expand internal storage. Leave the CHA powered.\n'
    else
        printf '\n  Restarting to finish.\n'
    fi
    sleep 3
    exit 200
}

storage_requested=no
storage_staged=no
boot_update=no
case ${1:-} in
    --boot-update) boot_update=yes;;
    --boot-update-wait-release) boot_update=yes; installer_release_pending=yes;;
esac
if [ "${1:-}" = --helper-expand-storage ]; then
    if ! storage_available; then
        echo '  Storage is already expanded or the supported layout, FEL patch or USB recovery files could not be verified.'
        wait_button
        exit 202
    fi
    installer_expand_choice || exit 202
    schedule_storage
    [ "$storage_staged" = no ] || restart_installer
    exit 202
fi
if ! cha_boot_matches_root; then
    echo '  The boot partition could not be matched to the running system. No changes made.'
    wait_button
    exit 202
fi
install_media=$cha_media
install_disk=$cha_disk_device
while :; do
    if [ -e /.cha-v14-backup ]; then
        installed_route=$(cat /.cha-v14-backup/route 2>/dev/null)
        set -- 'Update v14'
        if storage_available; then set -- "$@" 'Expand storage'; fi
        if [ "$install_media" = MMC ] && ! fel_is_ready; then
            set -- "$@" 'Enable USB recovery restart (FEL)'
        fi
        case "$installed_route" in
            upgrade)
                [ -f /.cha-v14-backup/inventory ] || exit 202
                set -- "$@" 'Undo upgrade';;
            first) ;;
            *) exit 202;;
        esac
    else
        set -- 'Upgrade to v14'
    fi

    if [ "$boot_update" = yes ]; then
        installer_action=$1
    else
        installer_menu 'CHOKO v14 INSTALLER' '' 0 "$@" 'Back' || exit 202
    fi
    case "$installer_action" in
        'Upgrade to v14')
            if [ "$install_media" = SD ]; then
                upgrade_details='  Updates Choko on the running SD card.
  Software FEL and storage expansion are unavailable for this SD installation.'
            else
                upgrade_details='  Includes USB recovery restart for backups and repairs.
  The original bootloader is backed up to this USB stick.'
            fi
            installer_confirm 'Upgrade to Choko v14?' "$upgrade_details" || {
                [ "$boot_update" = no ] && continue
                exit 202
            }
            if storage_layout_available && installer_expand_choice; then
                storage_requested=yes
            fi
            route=upgrade; break;;
        'Update v14')
            installer_confirm 'Update your v14 installation?' '  Your games, settings and Undo backup are kept.' || {
                [ "$boot_update" = no ] && continue
                exit 202
            }
            route=refresh; break;;
        'Undo upgrade')
            installer_confirm 'Undo the v14 upgrade?' '  Returns to the previous Choko version.
  Internal storage keeps its current size.' || continue
            route=undo; break;;
        'Enable USB recovery restart (FEL)')
            installer_confirm 'Enable USB recovery restart?' '  Adds a Helper option for connecting to a PC in recovery mode.
  Use it to back up or repair the CHA without opening the case.
  The original bootloader is backed up to this USB stick.' || continue
            route=enable-fel; break;;
        'Expand storage')
            installer_expand_choice || continue
            schedule_storage
            [ "$storage_staged" = no ] || restart_installer;;
        'Back') exit 202;;
    esac
done

printf '\033[H\033[2J\n  CHOKO v14 INSTALLER\n\n'
if ! cha_boot_matches_root || [ "$install_media:$install_disk" != "$cha_media:$cha_disk_device" ]; then
    echo '  The boot media changed. No changes made.'
    wait_button
    exit 202
fi
if [ "$route" = undo ]; then
    if ! run_install verify-undo / /boot "$folder/hackinstall.tar.xz" || ! fel_undo; then
        echo '  Undo stopped. Keep the CHA powered and retain the USB backup.'
        wait_button
        exit 202
    fi
fi
install_status=0
case "$route" in
    refresh) run_refresh / "$folder/hackinstall.tar.xz" || install_status=$?;;
    enable-fel) fel_enable || install_status=$?;;
    *) run_install "$route" / /boot "$folder/hackinstall.tar.xz" "$install_media" || install_status=$?;;
esac
case "$install_status" in
    0)
        if [ "$storage_requested" = yes ]; then schedule_storage; fi
        restart_installer;;
    2)
        echo '  Bootloader recovery required. Keep the CHA powered and retain the USB backup.'
        wait_button
        exit 202;;
esac
printf '\n  Update did not complete. Press an action button to return.\n'
wait_button
exit 202
