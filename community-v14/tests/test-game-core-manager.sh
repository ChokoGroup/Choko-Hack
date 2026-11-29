#!/bin/bash
set -euo pipefail
repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
source "$repo/src/choko/choko-game-cores.lib.sh"
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT

list="$test_dir/Arcade Favourites.txt"
choices="$test_dir/Arcade Favourites.cores.tsv"
cores="$test_dir/patches"
mkdir "$cores"
printf 'A 1 P 1989 strider.png strider.zip strider.ogg 0 Strider\r\nA 2 F 1999 sf.png sfiii3.zip sf.ogg 0 Street Fighter III: Third Strike\nA 0 P 1993 game.png /megadriv/md_game game.ogg 0 A Mega Drive Game\n' > "$list"
printf 'retro_load_game retro_api_version\n' > "$cores/cps3.so"
cp "$cores/cps3.so" "$cores/fbneo.so"
cp "$cores/cps3.so" "$cores/router.so"
cp "$cores/cps3.so" "$cores/fbneo - Lakka (3.5.1).so"
touch "$cores/other-helper.so"
[[ $(cha_core_installed "$cores") == $'cps3.so\nfbneo - Lakka (3.5.1).so\nfbneo.so' ]]
[[ $(cha_core_games "$list") == $'strider.zip\tStrider\nsfiii3.zip\tStreet Fighter III: Third Strike\nmd_game\tA Mega Drive Game' ]]

cha_core_save "$choices" sfiii3.zip cps3.so
cha_core_save "$choices" strider.zip fbneo.so
cha_core_save "$choices" md_game no-longer-installed.so
cha_core_save "$choices" deleted.zip cps3.so
cha_core_save "$choices" strider.zip ''
if cha_core_save "$choices" sfiii3.zip '../outside.so'; then exit 1; fi
config=$(cha_core_config "$list" "$choices" "$cores" /run/default.so)
[[ $config == "[cores]
list-default=/run/default.so
core0=$cores/cps3.so

[routes]
default=list-default
sfiii3.zip=core0" ]]

menu_calls=0
cha_pick() {
  menu_calls=$((menu_calls+1))
  case $menu_calls in
    1) [[ $3 == 'Strider [List default]' ]]; CHA_PICK=0;;
    2) [[ $3 == 'Use list default' && $4 == cps3.so ]]; CHA_PICK=2;;
    3) [[ $3 == 'Strider [fbneo - Lakka (3.5.1).so]' ]]; return 1;;
  esac
}
cha_message() { printf '%s\n' "$*" >&2; return 1; }
cha_core_manage_list 'Arcade Favourites' "$list" "$choices" "$cores"
grep -Fxq $'strider.zip\tfbneo - Lakka (3.5.1).so' "$choices"

# Simulate the mounted upstream default and record both binds in order.
CHA_ROOT=$test_dir/root
slot=$CHA_ROOT/usr/lib/libretro/fba_libretro.so
router=$CHA_ROOT/opt/capcom/core-router/router.so
work=$CHA_ROOT/run/cha-game-cores
mkdir -p "${slot%/*}" "${router%/*}" "$CHA_ROOT/run"
touch "$slot" "$router"
mount() { printf '%s\n' "$*" >> "$test_dir/mount-log"; }
umount() { printf 'unmount %s\n' "$*" >> "$test_dir/mount-log"; }
cha_core_activate "$list" "$choices" "$cores"
[[ -f $work/routes.conf ]]
[[ $(cat "$test_dir/mount-log") == "--bind $slot $work/default.so
--bind $router $slot" ]]
rm -r -- "$work"
mount() { [[ $2 != "$router" ]]; }
cha_core_activate "$list" "$choices" "$cores"
[[ ! -e $work ]]
cha_core_save "$choices" strider.zip ''
cha_core_save "$choices" sfiii3.zip ''
cha_core_activate "$list" "$choices" "$cores"
[[ ! -e $work ]]

mkdir -p "$CHA_ROOT/opt/capcom/core-router"
cp "$repo/src/router/effective-routes.awk" "$CHA_ROOT/opt/capcom/core-router/"
base="$test_dir/config"
cat > "$base" <<'EOF'
[cores]
fbneo=/opt/fbneo.so
cps3=/opt/cps3.so
[routes]
default=fbneo
sfiii3.zip=cps3
[roms]
sfiii3.zip=/opt/alternate/sfiii3.zip
[options:sfiii3.zip]
fbalpha2012_cps3_frameskip=1
EOF
routed="$test_dir/routed.tsv"
cha_core_save "$routed" sfiii3.zip list-default routed
cha_core_save "$routed" strider.zip list-default routed
effective=$(cha_core_routed_config "$list" "$routed" "$base")
grep -qx 'sfiii3.zip=fbneo' <<< "$effective"
! grep -E 'strider|alternate/sfiii3|frameskip' <<< "$effective"
cha_core_save "$routed" sfiii3.zip '' routed
[[ $(cha_core_routed_config "$list" "$routed" "$base") == "$(cat "$base")" ]]
printf 'PASS game parsing, menus, list defaults, routed overrides and failure recovery\n'

source "$repo/src/choko/choko-ui.lib.sh"
pack="$CHA_ROOT/mnt/CHA Choko Games Lists"
other="$CHA_ROOT/mnt/Unrelated utilities"
mkdir -p "$pack" "$other"
touch "$pack/usb_exec.sh" "$other/games1I.sh"
printf 'Core Manager for games lists\r\n' > "$pack/games1I.nfo"
printf 'Core Manager for games lists\n' > "$other/games1I.nfo"
printf '#!/bin/sh\npwd\nexit 202\n' > "$pack/games1I.sh"
chmod +x "$pack/games1I.sh"
[[ $(cha_usb_tool_paths "$CHA_ROOT/mnt" games1I.sh 'Core Manager for games lists') == "$pack/games1I.sh" ]]
cha_prepare_launch_script() { :; }
source "$repo/src/choko/choko-core-library.lib.sh"
result=0
cwd=$(cha_run_usb_tool "$pack/games1I.sh") || result=$?
[[ $result == 202 && $cwd == "$pack" ]]

cha_build_lists() { :; }
cha_pick() {
  [[ $1 == TOOLS ]] || return 1
  [[ $3 == 'Manage cores' && $4 == 'Import game list from USB' && $5 == 'Import games to internal storage' &&
     $8 == 'Export games to USB' && ${11} == 'Legacy USB list installer' ]] || exit 1
  [[ " $* " != *'Core Manager (USB)'* ]] || exit 1
  [[ " $* " != *'Test live list switching'* ]] || exit 1
  CHA_PICK=8
}
printf '#!/bin/sh\nexit 200\n' > "$pack/games1S.sh"
printf '(un)Install games in CHA / Download updater\n' > "$pack/games1S.nfo"
chmod +x "$pack/games1S.sh"
result=0
cha_tools_menu >/dev/null || result=$?
[[ $result == 200 ]]
printf 'PASS Helper USB tool discovery, working directory and reboot status\n'

(
  cha_load_settings
  [[ $_cha_usb_delay == 7 && $_cha_pause_delay == 150 ]]
  cha_mount_list_usb() { ((++attempts >= ready_at)); }
  sleep() { [[ $1 == 0.25 ]]; ((++waits)); }
  _cha_skip_list=On
  # Start with no storage or USB interface visible. Simulate a stick becoming ready after 7 seconds.
  ready_at=29
  for route in auto default lists; do
    attempts=0
    waits=0
    _cha_boot_lists_waited=0
    cha_wait_for_boot_lists "$route"
    [[ $attempts == 29 && $waits == 28 ]]
    cha_wait_for_boot_lists lists
    [[ $attempts == 29 && $waits == 28 ]]
  done
  attempts=0
  waits=0
  _cha_boot_lists_waited=0
  ready_at=1
  cha_wait_for_boot_lists lists
  [[ $attempts == 1 && $waits == 0 ]]
  attempts=0
  waits=0
  _cha_boot_lists_waited=0
  ready_at=99
  cha_wait_for_boot_lists auto
  [[ $attempts == 29 && $waits == 28 ]]
  mkdir -p "$CHA_ROOT/.choko"
  cfg="$CHA_ROOT/.choko/boot-settings.conf"
  printf 'wait_for_usb Off\n' > "$cfg"
  cha_load_settings
  [[ $_cha_usb_delay == 0 ]]
  cha_save_settings
  cha_load_settings
  [[ $_cha_usb_delay == 0 ]]
  _cha_boot_lists_waited=0
  cha_wait_for_boot_lists lists
  cha_wait_for_boot_lists auto
  [[ $attempts == 29 && $waits == 28 ]]
  for delay in 1 3 10; do
    printf 'usb_delay %s\nwait_for_usb Off\n' "$delay" > "$cfg"
    cha_load_settings
    [[ $_cha_usb_delay == "$delay" ]]
    cha_save_settings
    cha_load_settings
    [[ $_cha_usb_delay == "$delay" ]]
    _cha_boot_lists_waited=0
    attempts=0 waits=0
    cha_wait_for_boot_lists lists
    [[ $attempts == "$((delay*4+1))" && $waits == "$((delay*4))" ]]
  done
  printf 'usb_delay 11\nwait_for_usb On\n' > "$cfg"
  cha_load_settings
  [[ $_cha_usb_delay == 8 ]]
  mkdir -p "$CHA_ROOT/sys/block" "$CHA_ROOT/sys/devices/usb1/1-1/1-1:1.0/block/sdb" "$CHA_ROOT/sys/devices/platform/block/sda"
  ln -s ../devices/platform/block/sda "$CHA_ROOT/sys/block/sda"
  ln -s ../devices/usb1/1-1/1-1:1.0/block/sdb "$CHA_ROOT/sys/block/sdb"
  [[ $(cha_usb_list_disks) == sdb ]]
)
printf 'PASS configurable USB delay for boot, Helper, and chooser, including legacy preferences and no wait\n'

(
  cha_load_settings
  [[ $_cha_portrait_bezel == ribbed && $_cha_force_portrait_bezel == Off ]]
  _cha_portrait_bezel=modern
  _cha_force_portrait_bezel=On
  cha_save_settings
  cha_load_settings
  [[ $_cha_portrait_bezel == modern && $_cha_force_portrait_bezel == On ]]
  printf 'portrait_bezel invalid\nforce_portrait_bezel invalid\n' > "$CHA_ROOT/.choko/boot-settings.conf"
  cha_load_settings
  [[ $_cha_portrait_bezel == ribbed && $_cha_force_portrait_bezel == Off ]]
)
printf 'PASS portrait bezel settings default and persist\n'

(
  CHA_ROOT="$test_dir/boot-update-root"
  _cha_usb_delay=0
  cha_wait_for_usb_storage() { [[ $1 == 8 ]] || exit 1; }
  cha_build_lists() { :; }
  cha_wait_release() { released=yes; }
  cha_run_usb_tool() {
    [[ $1 == "$CHA_ROOT/mnt/CHA_MOD/usb_exec.sh" ]] || exit 1
    case $2 in
      --boot-update) [[ ${released:-no} == yes ]] || exit 1;;
      --boot-update-wait-release) [[ ${released:-no} == no ]] || exit 1;;
      *) exit 1;;
    esac
    return 200
  }
  mkdir -p "$CHA_ROOT/mnt/CHA_MOD"
  result=0
  cha_boot_usb_update || result=$?
  [[ $result == 1 ]]
  printf 'script\n' > "$CHA_ROOT/mnt/CHA_MOD/usb_exec.sh"
  result=0
  cha_boot_usb_update || result=$?
  [[ $result == 1 ]]
  printf 'payload\n' > "$CHA_ROOT/mnt/CHA_MOD/hackinstall.tar.xz"
  result=0
  cha_boot_usb_update || result=$?
  [[ $result == 200 ]]
  unset released
  printf '# Supports --boot-update-wait-release\n' > "$CHA_ROOT/mnt/CHA_MOD/usb_exec.sh"
  result=0
  cha_boot_usb_update || result=$?
  [[ $result == 200 ]]
)
printf 'PASS boot shortcut opens the new updater immediately and waits for release before launching older updaters\n'

source "$repo/src/choko/choko-core-library.lib.sh"
device_dir=$(cha_core_device_dir)
usb_dir=$pack/patches
mkdir -p "$device_dir" "$usb_dir"
printf 'retro_load_game retro_api_version Internal build\n' > "$device_dir/fbneo.so"
printf 'retro_load_game retro_api_version USB build\n' > "$usb_dir/fbneo.so"
[[ $(cha_core_resolve "$usb_dir" usb:fbneo.so) == "$usb_dir/fbneo.so" ]]
[[ $(cha_core_resolve "$usb_dir" device:fbneo.so) == "$device_dir/fbneo.so" ]]
new_name=$(cha_core_publish "$usb_dir/fbneo.so" "$device_dir" fbneo.so)
[[ $new_name == fbneo-*.so && $(cat "$device_dir/fbneo.so") == *'Internal build' ]]
cmp "$usb_dir/fbneo.so" "$device_dir/$new_name"
[[ $(cha_core_publish "$usb_dir/fbneo.so" "$device_dir" fbneo.so) == "$new_name" ]]
setting=$CHA_ROOT/.choko/core-overrides/device-default
cha_write_core_setting "$setting" "$new_name"
[[ $(cha_device_core_path) == "$device_dir/$new_name" ]]
declare -A _cha_core_modes=() _cha_core_files=() _cha_core_dirs=()
_cha_core_files[usb_example]=$pack/example.cores.tsv
_cha_core_dirs[usb_example]=$usb_dir
if cha_core_prepare_list_default usb_example; then exit 1; fi
cha_write_core_setting "$pack/example.default-core" device
[[ $(cha_core_prepare_list_default usb_example) == "$device_dir/$new_name" ]]
cha_write_core_setting "$pack/example.default-core" usb:fbneo.so
[[ $(cha_core_prepare_list_default usb_example) == "$usb_dir/fbneo.so" ]]
cha_write_core_setting "$pack/example.default-core" device:fbneo.so
[[ $(cha_core_prepare_list_default usb_example) == "$device_dir/fbneo.so" ]]
cp "$usb_dir/fbneo.so" "$usb_dir/another build.so"
mkdir -p "$usb_dir/default"
printf 'legacy fallback\n' > "$usb_dir/default/fba_libretro.so"
touch "$usb_dir/default/custom-old.so.core.conf"
cha_core_set_pack_default "$usb_dir" 'another build.so'
[[ $(cha_core_pack_markers "$usb_dir") == "$usb_dir/default/another build.so.core.conf" ]]
[[ -s $usb_dir/default/fba_libretro.so && -s $usb_dir/fbneo.so ]]
[[ $(cat "$pack/example.default-core") == device:fbneo.so ]]
cha_core_set_pack_default "$usb_dir" ''
[[ ! $(cha_core_pack_markers "$usb_dir") && -s $usb_dir/default/fba_libretro.so ]]
echo 'PASS USB pack default uses upstream marker format and preserves other cores and list settings'
cha_write_core_setting "$setting" factory
if cha_device_core_path; then exit 1; fi
printf 'PASS scoped USB cores, duplicate names and device defaults\n'

(
  cha_build_lists() { :; }
  cha_library_legacy_catalogues() { printf 'Legacy\t%s/.choko/Legacy.txt\n' "$CHA_ROOT"; }
  _array_menu_lists_names=('USB Trial' 'Main carousel' 'Legacy' 'Custom')
  _array_menu_lists_exec_paths=('usb_example' '""' 'legacy' 'custom')
  _var_menu_USB_number_of_lines=1
  declare -A _cha_core_lists=(
    [usb_example]="$pack/example.txt" ['""']="$CHA_ROOT/opt/capcom/assets/games.txt"
    [legacy]="$CHA_ROOT/.choko/Legacy.txt" [custom]="$CHA_ROOT/.choko/Custom.txt")
  cha_core_external_choices
  [[ ${external[*]} == 'usb_example custom' ]]
  [[ ${external_labels[0]} == '(USB) USB Trial' && ${external_labels[1]} == Custom ]]
)
echo 'PASS unified list discovery shows USB and custom entries without duplicate internal lists'

(
  source "$repo/src/choko/choko-game-library.lib.sh"
  source "$repo/src/choko/choko-game-library-menu.lib.sh"
  source "$repo/src/choko/choko-core-matrix.lib.sh"
  cha_library_init
  cha_library_transaction cha_library_new_list main 'Main carousel'
  cha_library_transaction cha_library_new_list 00000000000000000009 'Internal Collection' factory
  cha_build_lists() { :; }
  _array_menu_lists_names=('USB Trial · Media')
  _array_menu_lists_exec_paths=('usb_example')
  _var_menu_USB_number_of_lines=1
  declare -A _cha_core_lists=([usb_example]="$pack/example.txt")
  local_test_state() {
    local -a titles=() types=() keys=() sources=() scopes=() counts=() saved=() selected=()
    local -A captions=() options=()
    cha_core_matrix_collect
    [[ ${titles[0]} == 'Main carousel' && ${titles[1]} == 'Internal Collection' ]]
    [[ ${titles[2]} == '(USB) USB Trial · Media' && ${types[3]} == pack ]]
    local row i
    for row in 1 2 3; do
      for ((i=0;i<counts[row];++i)); do
        case "$row:${options[$row:$i]}" in 1:fbneo.so|2:usb:fbneo.so|3:fbneo.so) selected[row]=$i;; esac
      done
    done
    cha_core_matrix_save
  }
  local_test_state
  [[ $(cha_library_rows L 00000000000000000009 | cut -f4) == fbneo.so ]]
  [[ $(cat "$pack/example.default-core") == usb:fbneo.so ]]
  [[ $(cha_core_pack_markers "$usb_dir") == "$usb_dir/default/fbneo.so.core.conf" ]]
  [[ -s $device_dir/fbneo.so && -s $usb_dir/fbneo.so ]]
  mkdir -p "$CHA_ROOT/usr/sbin"
  printf '#!/bin/sh\n[ ! -e "%s" ] || exit 1\ntouch "%s"\nprintf "7\\n"\n' "$test_dir/drew" "$test_dir/drew" > "$CHA_ROOT/usr/sbin/readjoysticks"
  chmod +x "$CHA_ROOT/usr/sbin/readjoysticks"
  cha_wait_release() { :; }
  cha_core_matrix_menu > "$test_dir/core-matrix"
  grep -Fq 'CHOKO CORE MANAGER' "$test_dir/core-matrix"
  grep -Fq 'Internal Collection' "$test_dir/core-matrix"
  grep -Fq '(USB) USB Trial' "$test_dir/core-matrix"
  grep -Fq '(USB) Default core for this pack' "$test_dir/core-matrix"
  grep -Fq 'EXIT WITHOUT SAVING' "$test_dir/core-matrix"
  grep -Fq 'Coin: Back' "$test_dir/core-matrix"
  python3 - "$test_dir/core-matrix" <<'PY'
import re
import sys
from pathlib import Path

screen = Path(sys.argv[1]).read_bytes()
for corner in re.findall(rb"\x1b\[12m[IH]M+[;<]", screen):
    assert corner + b"\x1b[10m" in screen
assert len(re.findall(rb"\x1b\[12m[IH]M+[;<]", screen)) >= 2
right_edges = re.findall(rb"\x1b\[(\d+)G\x1b\[1;94m\x1b\[12m:", screen)
assert len(right_edges) >= 4 and set(right_edges) == {b"107"}
PY
)
echo 'PASS Choko Core Manager saves defaults and draws aligned rows with the normal text character set'

(
  source "$repo/src/choko/choko-game-library.lib.sh"
  source "$repo/src/choko/choko-game-library-menu.lib.sh"
  source "$repo/src/choko/choko-core-matrix.lib.sh"
  CHA_LIBRARY=$test_dir/context-library
  CHA_LIBRARY_STATE=$CHA_LIBRARY/catalogue.tsv
  printf 'A 2 F 1999 sf.png sfiii3.zip sf.ogg 0 Third Strike\nA 1 B 1989 strider.png strider.zip strider.ogg 0 Strider\n' > "$test_dir/matrix-games.txt"
  cp "$test_dir/matrix-games.txt" "$pack/example.txt"
  cha_library_transaction cha_library_capture main 'Main carousel' stock "$test_dir/matrix-games.txt" /dev/null factory
  cha_library_transaction cha_library_capture 00000000000000000007 'Other list' stock "$test_dir/matrix-games.txt" /dev/null factory
  declare -A _cha_core_lists=([usb_example]="$pack/example.txt")
  edit_matrix_game() {
    local -a titles=() types=() keys=() sources=() scopes=() counts=() saved=() selected=()
    local -A captions=() options=()
    local option
    cha_core_game_matrix_collect "$1" "$2" "$3"
    [[ ${titles[*]} == 'Third Strike Strider' ]]
    [[ ${captions[0:0]} == "List default [$4]" ]]
    for ((option=0;option<counts[0];++option)); do
      if [[ ${options[0:$option]} == "$5" ]]; then selected[0]=$option; break; fi
    done
    ((option<counts[0]))
    cha_core_matrix_save
  }
  edit_matrix_game internal main <(cha_library_catalogue main) 'CHA built-in core' fbneo.so
  [[ $(cha_library_row main sfiii3.zip | cut -f5) == fbneo.so ]]
  [[ $(cha_library_row main strider.zip | cut -f5) == - ]]
  [[ $(cha_library_row 00000000000000000007 sfiii3.zip | cut -f5) == - ]]
  cha_write_core_setting "$pack/example.default-core" usb:fbneo.so
  edit_matrix_game external usb_example "$pack/example.txt" fbneo.so device:fbneo.so
  [[ $(cha_core_read "$pack/example.cores.tsv") == $'sfiii3.zip\tdevice:fbneo.so' ]]
  [[ $(cat "$pack/example.default-core") == usb:fbneo.so ]]
  cha_core_factory_source() { printf '%s\n' "$slot"; }
  edit_matrix_game external usb_example "$pack/example.txt" fbneo.so factory
  [[ $(cha_core_read "$pack/example.cores.tsv") == $'sfiii3.zip\tfactory' ]]
  edit_matrix_game internal main <(cha_library_catalogue main) 'CHA built-in core' factory
  cha_pick() {
    [[ $1 == 'Third Strike | Current core [Built-in factory core]' && $2 == 1 &&
       $4 == 'Built-in factory core' ]] || exit 1
    CHA_PICK=1
  }
  cha_library_core_menu main sfiii3.zip 'Third Strike'
  [[ $(cha_library_row main sfiii3.zip | cut -f5) == factory ]]
  cha_pick() {
    [[ $1 == 'Main carousel' && $3 == 'Choko Game List Core Manager' ]] || exit 1
    if [[ -e $test_dir/game-matrix-opened ]]; then return 1; fi
    CHA_PICK=0
  }
  cha_core_game_matrix_menu() {
    [[ $1 == internal && $2 == main && $4 == 'Main carousel' ]] || exit 1
    cmp "$3" "$test_dir/matrix-games.txt"
    touch "$test_dir/game-matrix-opened"
  }
  cha_library_edit_menu main
  [[ -f $test_dir/game-matrix-opened ]]
)
echo 'PASS contextual per-game core table edits internal and USB games without changing other lists or defaults'

slot=$CHA_ROOT/usr/lib/libretro/fba_libretro.so
mkdir -p "${slot%/*}" "$CHA_ROOT/run"
printf 'factory core\n' > "$slot"
cat > "$pack/usb_exec.sh" <<'EOF'
#!/bin/sh
set -eu
pack=${0%/*}
if [ -f "$pack/patches/fba_libretro.so" ]; then
  printf 'pack core\n'
else
  echo "The file \"$pack/patches/fba_libretro.so\" is missing!"
  exit 200
fi
printf '%s\n' "$1"
EOF
chmod +x "$pack/usb_exec.sh"
digest=$(sha256sum "$pack/usb_exec.sh")
[[ $(cha_run_list_launcher "$pack/usb_exec.sh" 'CPS-3 Internal Trial') == 'CPS-3 Internal Trial' ]]
printf 'pack core\n' > "$pack/patches/fba_libretro.so"
[[ $(cha_run_list_launcher "$pack/usb_exec.sh" 'CPS-3 Internal Trial') == $'pack core\nCPS-3 Internal Trial' ]]
[[ $(sha256sum "$pack/usb_exec.sh") == "$digest" ]]
printf 'PASS Automatic Lists factory fallback and pack-core precedence\n'

cat > "$pack/games1I.sh" <<'EOF'
#!/bin/bash
_var_running_from_folder=${0%/*}
if [ -f "${_var_running_from_folder}/patches/fba_libretro.so" ]
then
  _array_cores_files=("${_var_running_from_folder}/patches/fba_libretro.so")
  if [ "${1:-}" = reset ]; then
            [ -f /.choko/patches/fba_libretro.so ] || cp "${_var_running_from_folder}/patches/fba_libretro.so" /.choko/patches/
  fi
  cat "${_array_cores_files[0]}"
else
  exit 200
fi
EOF
chmod +x "$pack/games1I.sh"
digest=$(sha256sum "$pack/games1I.sh")
[[ $(cha_run_list_launcher "$pack/games1I.sh") == 'pack core' ]]
mv "$pack/patches/fba_libretro.so" "$test_dir/pack-core-fixture"
[[ $(cha_run_list_launcher "$pack/games1I.sh" reset 2>&1) == 'factory core' ]]
[[ ! -e $pack/patches/fba_libretro.so && $(sha256sum "$pack/games1I.sh") == "$digest" ]]
mv "$test_dir/pack-core-fixture" "$pack/patches/fba_libretro.so"
printf 'PASS USB Core Manager uses the built-in core when the pack copy is absent\n'

cat > "$pack/games1S.sh" <<'EOF'
#!/bin/sh
_var_running_from_folder=${0%/*}
rm() { echo 'Unexpected global core deletion'; exit 97; }
if false; then
  :
elif [ ! -f /.choko/patches/fba_libretro.so ]
then
  printf 'copy USB core\n'
fi
echo -e "Deleting patches"; rm -rf /.choko/patches; _var_last_command_exitcode=$?
printf 'install catalogue\n'
EOF
chmod +x "$pack/games1S.sh"
rm "$pack/patches/fba_libretro.so"
[[ $(cha_run_usb_tool "$pack/games1S.sh") == $'Keeping the shared CHA core library.\ninstall catalogue' ]]
touch "$pack/patches/fba_libretro.so"
[[ $(cha_run_usb_tool "$pack/games1S.sh") == $'copy USB core\nKeeping the shared CHA core library.\ninstall catalogue' ]]
printf 'PASS Automatic Lists installer continues without a redundant default core\n'

(
  cha_core_is_arm_library() { [[ -f $1 ]]; }
  list='CPS3 Import Trial'
  printf 'retro_load_game retro_api_version CPS3 from stick\n' > "$usb_dir/cps3.so"
  printf 'retro_load_game retro_api_version Another build\n' > "$device_dir/cps3.so"
  printf 'redearth.zip\tusb:cps3.so\njojoba.zip\tusb:cps3.so\nsfiii.zip\tdevice:fbneo.so\n' > "$CHA_ROOT/.choko/$list.cores.tsv"
  cha_import_list_cores "$pack" "$list"
  imported=$(awk -F '\t' 'NR==1 {sub(/^device:/,"",$2); print $2}' "$CHA_ROOT/.choko/$list.cores.tsv")
  [[ $imported == cps3-*.so ]]
  cmp "$usb_dir/cps3.so" "$device_dir/$imported"
  [[ $(cha_core_resolve "$device_dir" "device:$imported") == "$device_dir/$imported" ]]
  grep -Fxq $'jojoba.zip\tdevice:'"$imported" "$CHA_ROOT/.choko/$list.cores.tsv"
  grep -Fxq $'sfiii.zip\tdevice:fbneo.so' "$CHA_ROOT/.choko/$list.cores.tsv"
)
printf 'PASS USB core assignments import, duplicate names and offline resolution\n'

mkdir -p "$CHA_ROOT/etc"
cha_pick() { CHA_PICK=1; }
cha_message() { :; }
cha_set_enabled() { [[ $* == 'wifi on' ]]; }
cha_enabled() { [[ $1 == wifi ]]; }
printf 'ctrl_interface=/var/run/wpa_supplicant\n' > "$CHA_ROOT/etc/wpa_supplicant.conf"
result=0
cha_core_require_wifi || result=$?
[[ $result == 47 ]]
printf 'network={\n}\n' >> "$CHA_ROOT/etc/wpa_supplicant.conf"
cha_core_require_wifi
printf 'PASS first-run Wi-Fi setup and configured downloads\n'

mkdir -p "$CHA_ROOT/etc/init.d" "$CHA_ROOT/.choko"
export CHA_ROOT
cat > "$CHA_ROOT/.choko/busybox" <<'EOF'
#!/bin/sh
[ "$1" = timeout ] && [ "$2" = 40 ] || exit 1
shift 2
exec "$@"
EOF
cat > "$CHA_ROOT/etc/init.d/S40network" <<'EOF'
#!/bin/sh
[ "$1" = start ] && [ "$CHA_NO_CLOCK_SYNC" = 0 ] || exit 1
echo ready >> "$CHA_ROOT/network-starts"
touch "$CHA_ROOT/clock-ready"
EOF
chmod +x "$CHA_ROOT/.choko/busybox" "$CHA_ROOT/etc/init.d/S40network"
iw() { [[ $* == 'dev wlan0 link' && -s $CHA_ROOT/network-starts ]] && printf 'Connected to test\n'; }
ip() { [[ $* == '-4 addr show dev wlan0' && -s $CHA_ROOT/network-starts ]] && printf '    inet 192.0.2.22/24\n'; }
date() { if [[ -e $CHA_ROOT/clock-ready ]]; then echo 1795303936; else echo 30; fi; }
if cha_download_network_ready; then exit 1; fi
cha_download_connect >/dev/null
cha_download_connect >/dev/null
[[ $(cat "$CHA_ROOT/network-starts") == ready ]]
rm "$CHA_ROOT/clock-ready"
cha_download_connect >/dev/null
[[ -e $CHA_ROOT/clock-ready && $(wc -l < "$CHA_ROOT/network-starts") -eq 2 ]]
unset -f date
printf 'PASS on-demand Wi-Fi, clock sync and existing connection reuse\n'

list='CPS-3 Internal Trial'
mkdir -p "$pack/roms/$list" "$pack/assets/games" "$pack/assets/sounds"
touch "$pack/roms/$list/"{redearth,jojoba,unknown}.zip
printf 'custom artwork\n' > "$pack/assets/games/owner.png"
printf 'custom music\n' > "$pack/assets/sounds/owner.ogg"
printf 'placeholder\n' > "$pack/assets/games/game01.png"
cat > "$pack/games_all.txt" <<'EOF'
A 3 F 1996 redearth.png redearth.zip redearth.ogg 0 Red Earth
A 3 F 1999 jojoba.png jojoba.zip jojoba.ogg 0 JoJo
EOF
cat > "$pack/$list.txt" <<'EOF'
B 3 F 1996 game01.png redearth.zip redearth.ogg 0 My Red Earth
C 3 F 1999 owner.png jojoba.zip owner.ogg 0 My JoJo
EOF
mkdir -p "$pack/assets/options" "$CHA_ROOT/opt/capcom/assets/options"
printf 'custom diagram\n' > "$pack/assets/options/redearth.png"
printf 'built-in diagram\n' > "$CHA_ROOT/opt/capcom/assets/options/jojoba.png"
printf '%s\n' assets/options/{redearth,jojoba,sfiii2}.png assets/options/large/redearth.png > \
  "$CHA_ROOT/opt/capcom/cha-control-diagrams.txt"
cha_list_media_fetch() {
  mkdir -p "${3}/${1%/*}"
  printf 'downloaded\n' > "$3/$1"
}
report=$(cha_list_fetch_media "$pack" "$list")
[[ ${report%%$'\n'*} == 'Downloaded 3 files. Games still missing artwork or music: 1.' ]]
grep -Fxq $'unknown\tunknown.zip\tArtwork\tassets/games/unknown.png' <<< "$report"
grep -Fxq $'unknown\tunknown.zip\tMusic\tassets/sounds/music/set2/unknown.ogg' <<< "$report"
grep -Fxq 'B 3 F 1996 redearth.png redearth.zip redearth.ogg 0 My Red Earth' "$pack/$list.txt"
grep -Fxq 'C 3 F 1999 owner.png jojoba.zip owner.ogg 0 My JoJo' "$pack/$list.txt"
[[ $(cat "$pack/assets/games/owner.png") == 'custom artwork' ]]
[[ $(cat "$pack/assets/sounds/owner.ogg") == 'custom music' ]]
[[ $(cat "$pack/assets/options/redearth.png") == 'custom diagram' ]]
[[ -s $pack/assets/options/large/redearth.png ]]
[[ ! -e $pack/assets/options/jojoba.png && ! -e $pack/assets/options/large/jojoba.png ]]
report=$(cha_list_fetch_media "$pack" "$list")
[[ ${report%%$'\n'*} == 'Downloaded 0 files. Games still missing artwork or music: 1.' ]]
(
  printf 'assets/options/large/jojoba.png\n' >> "$CHA_ROOT/opt/capcom/cha-control-diagrams.txt"
  cha_list_media_fetch() { return 1; }
  report=$(cha_list_fetch_media "$pack" "$list" jojoba.zip)
  [[ ${report%%$'\n'*} == 'Downloaded 0 files. Games still missing artwork or music: 0.' ]]
  grep -Fxq $'My JoJo\tjojoba.zip\tLarge control diagram\tassets/options/large/jojoba.png' <<< "$report"
)
printf 'PASS missing media, placeholders, custom files and repeat runs\n'

printf 'A 3 F 1999 sfiii3.png sfiii3.zip sfiii3.ogg 0 Street Fighter III 3rd Strike\n' >> "$pack/games_all.txt"
printf 'jojoba.zip\tdevice:cps3.so\n' > "$pack/$list.cores.tsv"
touch "$pack/roms/$list/"{sfiii3,neogeo}.zip
cha_list_add_new_roms "$pack" "$list"
cha_list_add_new_roms "$pack" "$list"
[[ $(grep -c ' sfiii3.zip ' "$pack/$list.txt") == 1 ]]
! grep -Fq ' neogeo.zip ' "$pack/$list.txt"
grep -Fxq 'C 3 F 1999 owner.png jojoba.zip owner.ogg 0 My JoJo' "$pack/$list.txt"
grep -Fxq $'jojoba.zip\tdevice:cps3.so' "$pack/$list.cores.tsv"
printf 'PASS existing catalogue gains new ROMs without duplicate rows or changing overrides\n'

(
  list='Automatic Media Trial'
  mkdir -p "$pack/roms/$list"
  printf 'A 3 F 1997 sfiii2.png sfiii2.zip sfiii2.ogg 0 2nd Impact\n' >> "$pack/games_all.txt"
  touch "$pack/roms/$list/"{redearth,sfiii2}.zip
  cp "$pack/CPS-3 Internal Trial.txt" "$pack/$list.txt"
  printf 'provided\n' > "$pack/assets/games/sfiii2.png"
  printf 'provided\n' > "$pack/assets/sounds/music/set2/sfiii2.ogg"
  cha_download_connect() { [[ $* == '15 3' ]] || return 1; printf 'connected\n' >> "$CHA_ROOT/media-network"; }
  cha_list_auto_fetch_media "$pack" "$list" >/dev/null
  [[ -s $pack/assets/games/sfiii2.png && -s $pack/assets/sounds/music/set2/sfiii2.ogg ]]
  [[ -s $pack/assets/options/sfiii2.png && ! -e $pack/assets/options/large/sfiii2.png ]]
  grep -Fq ' sfiii2.zip ' "$pack/$list.txt"
  cha_list_auto_fetch_media "$pack" "$list" >/dev/null
  [[ $(cat "$CHA_ROOT/media-network") == connected ]]
  CHA_MEDIA_DEADLINE=$SECONDS
  if cha_list_media_timeout; then exit 1; fi
)
printf 'PASS automatic media for new ROMs, no repeat fetch and bounded requests\n'
