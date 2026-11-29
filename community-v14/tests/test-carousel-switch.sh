#!/usr/bin/env bash
# Run in a disposable private mount namespace as root.
set -euo pipefail
repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
fixture=$(mktemp -d)
trap 'umount /mnt /run /opt; rm -rf -- "$fixture"' EXIT
mkdir -p "$fixture/opt/capcom" "$fixture/run" "$fixture/mnt"
mount --bind "$fixture/opt" /opt
mount --bind "$fixture/run" /run
mount --bind "$fixture/mnt" /mnt
app=/opt/capcom
session=/run/cha-carousel
cp "$repo/src/choko/choko-list-switch.sh" "$app/"
chmod +x "$app/choko-list-switch.sh"
cc -O2 -Wall -Wextra -Werror -I"$repo/src/include" "$repo/src/frontend/list-mount.c" -o "$app/cha-list-mount"
for library in preferences ui game-cores core-library game-library usb-library; do
    cp "$repo/src/choko/choko-$library.lib.sh" "$app/"
done
printf 'base\n' > "$app/current"
printf 'internal\n' > "$app/list0"
printf 'usb\n' > "$app/list1"
(
    # Use the boot script's staging logic, with a simulated boot picker.
    eval "$(sed -n '/^      cha_stage_carousel()/,/^      cha_launch_boot_option()/p' "$repo/src/choko/S20usbcheck" | sed '$d')"
    _array_menu_lists_names=('Main carousel' 'Internal collection' 'Updater')
    _array_menu_lists_exec_paths=('""' 'internal' 'tool')
    declare -A _cha_core_lists=() _cha_core_files=() _cha_core_dirs=() _cha_core_modes=()
    declare -A _cha_library_list_ids=([internal]=list)
    _var_menu_USB_number_of_lines=0
    export CHOKOVERSION=14.0.0 LUCKY=0
    cha_usb_list_entry() { return 1; }
    cha_prepare_launch_script() { :; }
    runMenuOption() { :; }
    if cha_stage_carousel 2; then exit 1; fi
    [[ ! -e $session ]]
    cha_stage_carousel 1
    cmp "$session/choices.tsv" <(printf '0\tMain carousel\n1\tInternal collection\n')
    . "$session/catalogue.sh"
    [[ $initial == 1 && $fallback == 0 && ${switchable[1]} == 1 && ! ${switchable[2]:-} ]]
    unset CHOKOVERSION LUCKY
    . "$session/catalogue.sh"
    bash -c '[[ $CHOKOVERSION == 14.0.0 && $LUCKY == 0 ]]'
    export CHOKOVERSION=14.0.0 LUCKY=0
    rm "$session/choices.tsv" "$session/catalogue.sh"
    rmdir "$session"
    LUCKY=10
    cha_stage_carousel 1
    . "$session/catalogue.sh"
    bash -c '[[ $LUCKY == 10 ]]'
)
cat > "$session/catalogue.sh" <<'EOF'
initial=0
fallback=0
export CHOKOVERSION=14.0.0 LUCKY=10
declare -A switchable=([0]=1 [1]=1 [2]=1)
runMenuOption() {
    [[ $(cat /opt/capcom/current) == base ]] || exit 126
    if [[ ${CHA_LIST_RECOVERY:-0} == 1 ]]; then
        [[ ! ${CHA_LIST_RUN:-} && ! ${CHA_LIST_SESSION:-} ]] || exit 126
        printf 'recovery\n' >> /run/launches
        return 0
    fi
    [[ -z $(ls -A "$CHA_LIST_RUN") ]] || exit 126
    printf '%s\n' "$1" >> /run/launches
    [[ $1 != 2 ]] || return 1
    if [[ $1 == 1 ]]; then
        # Match the version contract enforced by the upstream USB launcher.
        bash -c '[[ $CHOKOVERSION == 14.0.0 && $LUCKY == 10 ]]' || exit 126
    fi
    mount --bind "/opt/capcom/list$1" /opt/capcom/current
}
EOF
cat > "$app/cha-diagnose.sh" <<'EOF'
#!/usr/bin/bash
set -eu
if [[ ${CHA_LIST_RECOVERY:-0} == 1 ]]; then
    [[ $(cat /opt/capcom/current) == base ]]
    exit $?
fi
if [[ ${CHA_FIXTURE_EARLY_EXIT:-0} == 1 ]]; then exit 0; fi
if [[ $CHA_LIST_CURRENT == 0 ]]; then expected=internal; else expected=usb; fi
[[ $(cat /opt/capcom/current) == "$expected" ]] || exit 126
touch "$CHA_LIST_RUN/old-cores"
touch "$CHA_LIST_RUN/ready"
if [[ ${CHA_FIXTURE_AB:-0} == 1 ]]; then
    [[ $CHA_HANDOFF_CASE != 4 ]] || exit 0
    printf '%s\n' "$((1-CHA_LIST_CURRENT))" > "$CHA_LIST_SESSION/request"
    exit 73
fi
case $(wc -l </run/launches) in
    1) printf '1\n' > "$CHA_LIST_SESSION/request";;
    2) printf '2\n' > "$CHA_LIST_SESSION/request";;
    4) printf '0\n' > "$CHA_LIST_SESSION/request";;
    5) exit 0;;
    *) exit 126;;
esac
exit 73
EOF
chmod +x "$app/cha-diagnose.sh"
"$app/choko-list-switch.sh"
cmp /run/launches <(printf '0\n1\n2\n1\n0\n')
grep -Fxq base "$app/current"
! compgen -G "$session/list.*"
echo 'PASS carousel switches internal and USB lists with fresh mounts and returns to the previous list on a preparation failure'
: > /run/launches
CHA_FIXTURE_EARLY_EXIT=1 "$app/choko-list-switch.sh"
cmp /run/launches <(printf '0\nrecovery\n')
echo 'PASS early carousel exit returns to the normal launcher with test mounts detached'
: > /run/launches
touch /mnt/CHA-HANDOFF-TRACE.flag
CHA_FIXTURE_AB=1 "$app/choko-list-switch.sh"
cmp /run/launches <(printf '0\n1\n0\n1\n0\n')
sed -n 's/^.*switch=\([1-4]\) old carousel exited, starting next list$/\1/p' /mnt/CHA-HANDOFF-TRACE.txt |
    cmp - <(printf '1\n2\n3\n4\n')
[[ $(grep -c 'late framebuffer repaint unavailable' /mnt/CHA-HANDOFF-TRACE.txt) == 4 ]]
echo 'PASS USB trace records preparation and repaint for each switch'
