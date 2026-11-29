#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo/src/choko/choko-ui.lib.sh"
export CHA_ROOT=$(mktemp -d)
trap 'rm -rf -- "$CHA_ROOT"' EXIT
mkdir -p "$CHA_ROOT/usr/sbin"
cat > "$CHA_ROOT/usr/sbin/readjoysticks" <<'INPUT'
#!/bin/sh
head -n 1 "$CHA_ROOT/input"
sed '1d' "$CHA_ROOT/input" > "$CHA_ROOT/next"
mv "$CHA_ROOT/next" "$CHA_ROOT/input"
INPUT
chmod +x "$CHA_ROOT/usr/sbin/readjoysticks"
cha_wait_release() { :; }
cha_draw_menu() {
  local page=$1 sel=$2
  shift 2
  printf '%s | %s | %s\n' "$page" "$sel" "$*" >> "$CHA_ROOT/pages"
}
printf '%s\n' 0 > "$CHA_ROOT/input"
CHA_PICK_PAGED=1 cha_pick MENU 0 {1..19}
grep -Fxq 'MENU | 0 | 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 Back' "$CHA_ROOT/pages"
: > "$CHA_ROOT/pages"
printf '%s\n' R D 0 > "$CHA_ROOT/input"
if CHA_PICK_PAGED=1 cha_pick MENU 0 {1..20}; then exit 1; fi
grep -Fxq 'MENU (1/2) | 0 | 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19' "$CHA_ROOT/pages"
grep -Fxq 'MENU (2/2) | 0 | 20 Back' "$CHA_ROOT/pages"
grep -Fxq 'MENU (2/2) | 1 | 20 Back' "$CHA_ROOT/pages"
: > "$CHA_ROOT/pages"
printf '%s\n' R L U 0 > "$CHA_ROOT/input"
CHA_PICK_PAGED=1 cha_pick MENU 20 {1..40} Back
[[ $CHA_PICK == 19 ]]
grep -Fxq 'MENU (2/3) | 0 | 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39' "$CHA_ROOT/pages"
grep -Fxq 'MENU (3/3) | 0 | 40 Back' "$CHA_ROOT/pages"
grep -Fxq 'MENU (1/3) | 19 | 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20' "$CHA_ROOT/pages"
: > "$CHA_ROOT/pages"
printf '%s\n' R 0 > "$CHA_ROOT/input"
_var_screen_rows=17 CHA_PICK_PAGED=1 cha_pick MENU 0 {1..12}
[[ $CHA_PICK == 10 ]]
grep -Fxq 'MENU (2/2) | 0 | 11 12 Back' "$CHA_ROOT/pages"
: > "$CHA_ROOT/pages"
printf '%s\n' 0 > "$CHA_ROOT/input"
_var_screen_rows=22 CHA_PICK_PAGED=1 cha_pick MENU 0 {1..15}
grep -Fxq 'MENU | 0 | 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 Back' "$CHA_ROOT/pages"
echo 'PASS 20-item pages, full option sets, selectable Back, page shortcuts and smaller displays'
printf '%s\n' D 0 > "$CHA_ROOT/input"
if cha_pick MENU 0 Option Back; then exit 1; fi

. "$repo/src/choko/choko-game-library.lib.sh"
. "$repo/src/choko/choko-game-library-menu.lib.sh"
printf '%s\n' idle idle L 5 4 6 > "$CHA_ROOT/input"
cha_library_enter_name 'RENAME GAME LIST' 'Ab' > "$CHA_ROOT/rename"
[[ $CHA_LIBRARY_NAME == 'A B' ]]
[[ $(grep -Fo $'\033[2J' "$CHA_ROOT/rename" | wc -l) -eq 1 ]]
[[ $(grep -Fo $'\033[4;1H' "$CHA_ROOT/rename" | wc -l) -eq 4 ]]
grep -Fq 'A: Backspace   B: Space   C: Change case' "$CHA_ROOT/rename"
grep -Fq 'Start: Save   Coin: Cancel' "$CHA_ROOT/rename"
printf '%s\n' 4 5 U 6 > "$CHA_ROOT/input"
cha_library_enter_name 'RENAME GAME LIST' 'List' > "$CHA_ROOT/rename"
[[ $CHA_LIBRARY_NAME == 'List a' ]]
grep -Fq 'Case: Lowercase' "$CHA_ROOT/rename"
printf '%s\n' 0 3 6 > "$CHA_ROOT/input"
cha_library_enter_name 'RENAME GAME LIST' 'AB' > "$CHA_ROOT/rename"
[[ $CHA_LIBRARY_NAME == A ]]
printf '%s\n' 7 > "$CHA_ROOT/input"
if cha_library_enter_name 'DUPLICATE GAME LIST' 'Copy' > "$CHA_ROOT/rename"; then exit 1; fi
echo 'PASS text entry uses A/B/C for backspace, space and case, Start to save and Coin to cancel'

printf '%s\n' 7 > "$CHA_ROOT/input"
cha_system_shortcuts > "$CHA_ROOT/shortcuts"
awk '/  In game$|  In the carousel$|  System power and recovery$/ {if (prev!="") exit 1; ++seen}
     {prev=$0} END {exit !(seen==3)}' "$CHA_ROOT/shortcuts"
echo 'PASS system shortcut sections have blank separators'

(
  export CHA_ROOT="$CHA_ROOT/helper"
  mkdir -p "$CHA_ROOT/usr/sbin"
  . "$repo/src/choko/choko-preferences.lib.sh"
  sleep() { :; }
  cha_now() { [[ -e $CHA_ROOT/released ]] || exit 2; printf '100\n'; }
  cat > "$CHA_ROOT/usr/sbin/readjoysticks" <<'INPUT'
#!/bin/sh
set -eu
grep -q '^CHOKO STARTUP | 0 | Launch Capcom Home Arcade' "$CHA_ROOT/pages"
if [ "${3:-}" = -b ]; then
    if [ -s "$CHA_ROOT/held" ]; then
        head -n 1 "$CHA_ROOT/held"
        sed '1d' "$CHA_ROOT/held" > "$CHA_ROOT/next"
        mv "$CHA_ROOT/next" "$CHA_ROOT/held"
    else
        touch "$CHA_ROOT/released"
        printf '0000000000000000\n'
    fi
else
    test -e "$CHA_ROOT/released"
    test -s "$CHA_ROOT/input"
    head -n 1 "$CHA_ROOT/input"
    sed '1d' "$CHA_ROOT/input" > "$CHA_ROOT/next"
    mv "$CHA_ROOT/next" "$CHA_ROOT/input"
fi
INPUT
  chmod +x "$CHA_ROOT/usr/sbin/readjoysticks"
  printf '%s\n' 0000001100000000 0000000100000000 > "$CHA_ROOT/held"
  printf '%s\n' D 0 > "$CHA_ROOT/input"
  result=0
  _cha_timeout=10 cha_boot_helper > "$CHA_ROOT/helper-output" || result=$?
  [[ $result == 20 && -e $CHA_ROOT/released && ! -s $CHA_ROOT/input ]]
  ! grep -qi 'release' "$CHA_ROOT/helper-output"
  grep -Fq 'Launching Capcom Home Arcade in 10 seconds' "$CHA_ROOT/helper-output"
)
echo 'PASS Helper renders before release and waits to start the countdown and accept input'

(
  CHA_ROOT="$CHA_ROOT/eject"
  mkdir -p "$CHA_ROOT/proc"
  : > "$CHA_ROOT/proc/mounts"
  calls=
  cha_usb_list_disks() { printf 'sdb\n'; }
  cha_message() { message=$1; }
  sync() { calls+=s; }
  umount() { [[ $1 == "$CHA_ROOT/mnt" ]]; calls+=u; [[ ${busy:-0} == 0 ]]; }
  cha_eject_usb
  [[ ! $calls && $message == 'No USB drive is mounted.' ]]
  printf '/dev/mmcblk2p1 %s/mnt vfat rw 0 0\n' "$CHA_ROOT" > "$CHA_ROOT/proc/mounts"
  cha_eject_usb
  [[ ! $calls && $message == 'Could not identify the mounted drive as USB storage.' ]]
  printf '/dev/sdb1 %s/mnt vfat rw 0 0\n' "$CHA_ROOT" > "$CHA_ROOT/proc/mounts"
  busy=1 cha_eject_usb
  [[ $calls == su && $message == 'The USB drive could not be ejected.'* ]]
  calls=
  _cha_boot_lists_waited=1
  cha_eject_usb
  [[ $calls == su && $message == 'It is safe to remove the USB drive now.' && $_cha_boot_lists_waited == 0 ]]
)
echo 'PASS USB eject flushes and unmounts USB storage and handles busy or absent drives'

(
  mkdir -p "$CHA_ROOT/mnt/Test Pack/roms/USB Trial"
  cha_build_lists() { :; }
  cha_list_rom_keys() { [[ $1 == *'/USB Trial' ]] && printf 'example.zip\n'; }
  cha_enabled() { [[ $1 == wifi ]]; }
  cha_core_wifi_configured() { :; }
  cha_list_add_new_roms() { touch "$CHA_ROOT/changed"; }
  folders=0
  cha_pick() {
    case $1 in
      'IMPORT FROM USB')
        folders=$((folders+1))
        if ((folders==2)); then return 1; fi
        CHA_PICK=0;;
      'FETCH MISSING GAME MEDIA BEFORE IMPORT?') return 1;;
      *) exit 1;;
    esac
  }
  cha_library_import_menu main
  [[ $folders == 2 ]]
  [[ ! -e $CHA_ROOT/changed ]]
)
echo 'PASS Back from the pre-import fetch prompt returns to the USB folder picker'

(
  . "$repo/src/choko/choko-game-cores.lib.sh"
  . "$repo/src/choko/choko-core-library.lib.sh"
  cha_library_title() { printf 'Main carousel\n'; }
  cha_library_rows() {
    case $1 in
      L) printf 'L\tmain\tMain carousel\tfactory\n';;
      E) printf 'E\tmain\t-\t1944.zip\t-\tA 2 S 2000 game.png 1944.zip game.ogg 0 1944\n';;
    esac
  }
  cha_library_catalogue() { printf 'A 2 S 2000 game.png 1944.zip game.ogg 0 1944\n'; }
  cha_library_row() { cha_library_rows E; }
  : > "$CHA_ROOT/pages"
  # Open the game and its core picker. Coin goes to the game, the visible
  # Back row goes to the game picker, then Coin goes to the selected list.
  printf '%s\n' D D D 0 0 0 7 U 0 7 7 > "$CHA_ROOT/input"
  cha_library_edit_menu main
  awk '{sub(/ [|] [0-9]+ [|] .*/, "")} $0!=prior {print; prior=$0}' "$CHA_ROOT/pages" > "$CHA_ROOT/navigation"
  diff -u <(printf '%s\n' 'Main carousel' 'SELECT A GAME' '1944' \
    '1944 | Current core [Built-in core]' '1944' 'SELECT A GAME' 'Main carousel') \
    "$CHA_ROOT/navigation"
)
echo 'PASS Coin and Back return one level at a time from the per-game tools'

mkdir -p "$CHA_ROOT/.choko"
cha_library_legacy_catalogues() { printf 'Trial\t%s/.choko/Trial.txt\n' "$CHA_ROOT"; }
cha_library_list_deleted() { return 1; }
cha_library_title() { printf 'Trial\n'; }
cha_library_rows() { printf 'migrated\n'; }
cha_pick() {
  case $1 in
    'MIGRATE OLDER INTERNAL LISTS') CHA_PICK=0;;
    'SHARED LIBRARY VERIFIED') CHA_PICK=1; CHA_PICK_ROW=1;;
    *) return 1;;
  esac
}
cha_library_transaction() {
  if [[ $1 == cha_library_prepare_release ]]; then
    grep -Fq 'Remove verified old ROM copies [Please wait. Removing old ROMs...]' "$CHA_ROOT/migrate"
  fi
}
cha_message() { printf '%s\n' "$1"; }
cha_library_migrate_menu > "$CHA_ROOT/migrate"
grep -Fq 'Verified old ROM copies were removed.' "$CHA_ROOT/migrate"
echo 'PASS migration shows the cleanup message before touching old ROMs'
