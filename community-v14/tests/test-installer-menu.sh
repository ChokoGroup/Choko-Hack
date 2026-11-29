#!/bin/sh
set -eu
repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo/installer/menu.sh"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export CHA_TEST_INPUT="$scratch/input"
export CHA_TEST_HELD="$scratch/held" CHA_TEST_OUTPUT="$scratch/output"
reader="$scratch/reader"
cat > "$reader" <<'EOF'
#!/bin/sh
if [ "${3:-}" = -b ]; then
    grep -q 'Release the buttons to continue' "$CHA_TEST_OUTPUT" || exit 2
    queue=$CHA_TEST_HELD
else
    test ! -s "$CHA_TEST_HELD" || exit 2
    queue=$CHA_TEST_INPUT
fi
test -s "$queue" || exit 1
head -n 1 "$queue"
tail -n +2 "$queue" > "$queue.next"
mv "$queue.next" "$queue"
EOF
chmod +x "$reader"

printf '%s\n' D 4 > "$CHA_TEST_INPUT"
installer_menu 'CHOKO v14 INSTALLER' '' 0 'Upgrade to v14' 'Back' > "$scratch/output"
test "$installer_action" = Back
grep -Fq 'Player 1 joystick: Move    Action button: Confirm' "$scratch/output"

printf '%s\n' 6 7 0 > "$CHA_TEST_INPUT"
if installer_expand_choice > "$scratch/output"; then
    echo 'Storage expansion must be opt-in.' >&2
    exit 1
fi
test "$installer_action" = No
grep -Fq '> No' "$scratch/output"
grep -Fq 'Maximise built-in storage?' "$scratch/output"

printf '%s\n' L 5 > "$CHA_TEST_INPUT"
installer_expand_choice > "$scratch/output"
test "$installer_action" = Yes
grep -Fq 'play them without a USB stick.' "$scratch/output"

printf '%s\n' 5 > "$CHA_TEST_INPUT"
if installer_confirm 'Update your v14 installation?' '' > "$scratch/output"; then exit 1; fi
test "$installer_action" = No
if grep -Fq Back "$scratch/output"; then exit 1; fi

echo 'PASS joystick selection, confirmation by any action button, and storage default No'

check_helper_storage() (
    set -- --helper-expand-storage
    storage_available() { return 0; }
    storage_stage() { : > "$scratch/staged"; }
    sleep() { :; }
    touch() { :; }
    . "$repo/installer/usb.sh"
)
printf '%s\n' 0 > "$CHA_TEST_INPUT"
if check_helper_storage > "$scratch/output"; then exit 1; else test "$?" = 202; fi
test ! -e "$scratch/staged"
printf '%s\n' U 0 > "$CHA_TEST_INPUT"
if check_helper_storage > "$scratch/output"; then exit 1; else test "$?" = 200; fi
test -e "$scratch/staged"
grep -Fq 'Restarting to expand internal storage' "$scratch/output"
echo 'PASS Helper expansion requires confirmation and requests a restart on success'

check_boot_update() (
    storage_layout_available() { return 1; }
    run_install() { printf '%s\n' "$1" > "$scratch/installed"; }
    sleep() { :; }
    touch() { :; }
    . "$repo/installer/usb.sh"
)
printf '%s\n' 0 > "$CHA_TEST_INPUT"
if check_boot_update --boot-update > "$scratch/output"; then exit 1; else test "$?" = 202; fi
grep -Fq 'Upgrade to Choko v14?' "$scratch/output"
test ! -e "$scratch/installed"
printf '%s\n' U 0 > "$CHA_TEST_INPUT"
if check_boot_update --boot-update > "$scratch/output"; then exit 1; else test "$?" = 200; fi
test "$(cat "$scratch/installed")" = upgrade
echo 'PASS boot update opens the confirmation directly and requires Yes before installation'

rm "$scratch/installed"
printf '%s\n' 0001110000000000 0000010000000000 > "$CHA_TEST_HELD"
printf '%s\n' U 0 > "$CHA_TEST_INPUT"
if check_boot_update --boot-update-wait-release > "$scratch/output"; then exit 1; else test "$?" = 202; fi
test ! -e "$scratch/installed"
grep -Fq '> No' "$scratch/output"
test "$(cat "$CHA_TEST_INPUT")" = "$(printf '%s\n' U 0)"
printf '%s\n' 0001110000000000 0000010000000000 0000000000000000 > "$CHA_TEST_HELD"
if check_boot_update --boot-update-wait-release > "$scratch/output"; then exit 1; else test "$?" = 200; fi
test "$(cat "$scratch/installed")" = upgrade
echo 'PASS boot confirmation renders before release and ignores input until every button is up'
