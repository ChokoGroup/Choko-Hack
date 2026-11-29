#!/usr/bin/env bash
set -euo pipefail
repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
for lib in game-cores core-library game-library usb-library game-library-menu; do
  . "$repo/src/choko/choko-$lib.lib.sh"
done
CHA_ROOT=$(mktemp -d)
trap 'rm -rf -- "$CHA_ROOT"' EXIT
pack="$CHA_ROOT/mnt/Automatic Lists"
mkdir -p "$pack"/roms/{Arcade,Other} "$pack"/assets/{games,options/large,sounds/music/set2} "$CHA_ROOT/run"
touch "$pack/usb_exec.sh"
printf 'A 1 B 1993 shared.png dino.zip unique.ogg 0 Dinosaurs\nA 0 B 1990 b.png b.zip b.ogg 0 Game B\n' > "$pack/Arcade.txt"
printf 'A 1 B 1993 shared.png other.zip other.ogg 0 Other game\n' > "$pack/Other.txt"
printf 'dinosaur ROM\n' > "$pack/roms/Arcade/dino.zip"
printf 'b ROM\n' > "$pack/roms/Arcade/b.zip"
printf 'other ROM\n' > "$pack/roms/Other/other.zip"
printf 'BIOS\n' > "$pack/roms/Arcade/neogeo.zip"
printf 'SAVE\n' > "$pack/roms/Arcade/dino.hi"
printf 'shared art\n' > "$pack/assets/games/shared.png"
printf 'unique song\n' > "$pack/assets/sounds/music/set2/unique.ogg"
printf 'unused unknown\n' > "$pack/assets/games/not-listed.png"
printf 'dino.zip\tfactory\n' > "$pack/Arcade.cores.tsv"
printf 'device\n' > "$pack/Arcade.default-core"
cha_usb_set_profile "$pack/Arcade.txt" dino.zip C
cha_usb_set_tag "$pack/Arcade.metadata.tsv" dino.zip 5 cps2
cha_usb_set_tag "$pack/Arcade.metadata.tsv" dino.zip 6 Platformer
cha_usb_metadata "$pack" Arcade "$pack/Arcade.txt"
grep -Fxq $'dino.zip\tcps2\tPlatformer\t1993' "$CHA_ROOT/run/cha-library-metadata.tsv"
grep -q '^C 1 B 1993' "$pack/Arcade.txt"
cha_usb_hide_list "$pack" Arcade
cha_usb_list_hidden "$pack" Arcade
[[ -f $pack/Arcade.txt && -f $pack/roms/Arcade/dino.zip ]]
cha_usb_restore_list "$pack" Arcade
! cha_usb_list_hidden "$pack" Arcade
cha_usb_duplicate "$pack" Arcade 'Another list'
cmp "$pack/Arcade.cores.tsv" "$pack/Another list.cores.tsv"
cmp "$pack/roms/Arcade/neogeo.zip" "$pack/roms/Another list/neogeo.zip"
[[ ! -e $pack/roms/Another\ list/dino.hi ]]
if cha_usb_duplicate "$pack" Arcade 'another list'; then exit 1; else [[ $? == 3 ]]; fi
cha_usb_exclude_game "$pack" Arcade b.zip
! cha_usb_filter_catalogue "$pack" Arcade "$pack/Arcade.txt" | grep -Fq b.zip
[[ -s $pack/roms/Arcade/b.zip ]]

plan=$(cha_usb_cleanup_plan "$pack" Arcade "$pack/Arcade.txt")
[[ $plan == *roms/Arcade/dino.zip* && $plan != *unique.ogg* && $plan != *shared.png* &&
   $plan != *neogeo.zip* && $plan != *dino.hi* && $plan != *not-listed.png* ]]
printf 'a changed ROM\n' >> "$pack/roms/Arcade/dino.zip"
if cha_usb_clean_list "$pack" Arcade "$plan"; then exit 1; else [[ $? == 3 ]]; fi
! cha_usb_list_hidden "$pack" Arcade
plan=$(cha_usb_cleanup_plan "$pack" Arcade "$pack/Arcade.txt")
(
  rm() {
    if [[ $2 == "$pack/roms/Arcade/b.zip" ]]; then return 1; fi
    command rm "$@"
  }
  if cha_usb_clean_list "$pack" Arcade "$plan"; then exit 1; fi
)
cha_usb_list_hidden "$pack" Arcade
state=$(cha_usb_state "$pack" Arcade)
[[ $(cat "$state/cleanup") == pending && ! -e $pack/roms/Arcade/dino.zip ]]
plan=$(cha_usb_cleanup_plan "$pack" Arcade "$state/catalogue.txt")
cha_usb_clean_list "$pack" Arcade "$plan"
[[ $(cat "$state/cleanup") == done && ! -e $pack/Arcade.txt && ! -e $pack/Arcade.cores.tsv ]]
[[ -f $pack/roms/Arcade/neogeo.zip && -f $pack/roms/Arcade/dino.hi && -f $pack/assets/sounds/music/set2/unique.ogg ]]
echo 'PASS USB metadata, independent duplication, reversible removal, stale preview and interrupted shared-file cleanup'

view=$CHA_ROOT/view
mkdir -p "$view"/{roms,games,sounds/music/set2,options/large}
printf 'C 3 F 1999 sf.png sfiii3.zip sf.ogg 0 Third Strike\nA 1 B 1993 shared.png other.zip other.ogg 0 Another ROM\n' > "$view/games.txt"
printf 'sfiii3.zip\tcps3.so\n' > "$view/cores.tsv"
printf 'sfiii3.zip\tcps3\tFighter\t1999\n' > "$view/metadata.tsv"
printf 'SF3 ROM\n' > "$view/roms/sfiii3.zip"
printf 'Different ROM\n' > "$view/roms/other.zip"
printf 'art\n' > "$view/games/sf.png"
printf 'song\n' > "$view/sounds/music/set2/sf.ogg"
cha_usb_merge_plan "$pack" Other "$view"
grep -Fxq roms/Other/other.zip "$view/merge/conflicts"
grep -Fxq sfiii3.zip "$view/merge/included"
cha_usb_prepare_merge "$pack" Other "$view"
state=$(cha_usb_state "$pack" Other)
if cha_usb_hide_list "$pack" Other; then exit 1; fi
if cha_usb_clean_list "$pack" Other "$(cha_usb_cleanup_plan "$pack" Other "$pack/Other.txt")"; then exit 1; fi
[[ ! -e $state/removed && ! -e $state/cleanup ]]
mv -- "$state/merge/files/roms/Other/sfiii3.zip" "$pack/roms/Other/sfiii3.zip"
printf 'changed after interruption\n' > "$pack/roms/Other/sfiii3.zip"
if cha_usb_finish_merge "$pack" Other; then exit 1; else [[ $? == 3 ]]; fi
! grep -Fq sfiii3.zip "$pack/Other.txt"
cp -- "$view/roms/sfiii3.zip" "$pack/roms/Other/sfiii3.zip"
cha_usb_finish_merge "$pack" Other
[[ ! -e $state/merge && $(cat "$pack/roms/Other/other.zip") == 'other ROM' ]]
cmp "$view/games/sf.png" "$pack/assets/games/sf.png"
grep -Fxq $'sfiii3.zip\tdevice:cps3.so' "$pack/Other.cores.tsv"
grep -Fxq $'M\tusb\tusb\tsfiii3.zip\tcps3\tFighter' "$pack/Other.metadata.tsv"
echo 'PASS USB merge detects conflicts, verifies committed files on retry, and carries games, media and core assignments'

declare -A _cha_core_lists=([usb]="$pack/Other.txt") _cha_core_files=([usb]="$pack/Other.cores.tsv")
declare -A _cha_core_dirs=([usb]="$pack/patches") _cha_core_modes=()
cha_usb_list_entry usb
cha_pick() {
  [[ $1 == '(USB) Other' && $3 == 'Choko Game List Core Manager' && $4 == 'Manage a game in this list' &&
     $5 == 'Choose list default core' && $6 == 'Copy list to internal storage' &&
     ${*:3} != *'Set as default'* && ${*:3} != *'Import games from USB'* ]] || exit 1
  return 1
}
cha_usb_edit_menu usb
echo 'PASS the USB menu offers a whole-list copy to internal storage'

(
  _cha_core_lists[internal]="$CHA_ROOT/.choko/Internal.txt"
  _cha_core_lists[custom]="$pack/Other.txt"
  _cha_core_dirs[custom]="$pack/patches"
  _cha_core_modes[custom]=preset
  cha_core_external_choices() { external=(internal custom usb); }
  cha_pick() {
    [[ $1 == 'IMPORT GAME LIST FROM USB' && $2 == 0 && $# == 3 && $3 == Other ]] || exit 1
    CHA_PICK=0
  }
  cha_usb_copy_list() { [[ $1 == usb ]]; }
  cha_usb_copy_list_picker
)
echo 'PASS the Tools source picker offers standard USB lists without internal or fixed-profile entries'

cha_library_init
setname='Arcade full copy'
mkdir -p "$pack/roms/$setname/nested" "$pack/patches/$setname"
printf 'second test ROM\n' > "$pack/roms/$setname/z.zip"
printf 'first test ROM\n' > "$pack/roms/$setname/nested/a.zip"
printf 'Neo Geo BIOS\n' > "$pack/roms/$setname/neogeo.zip"
printf 'retro_load_game retro_api_version\n' > "$pack/patches/arcade-test.so"
touch "$pack/patches/$setname/arcade-test.so.core.conf"
printf 'A 1 B 1992 z.png z.zip z.ogg 0 First in catalogue\nE 2 B 1993 a.png nested/a.zip a.ogg 0 Second in catalogue\n' > "$pack/$setname.txt"
internal=deadbeefdeadbeef0011
cha_library_transaction cha_usb_copy_to_internal "$internal" "$pack" "$setname"
[[ $(cha_library_title "$internal") == "$setname" ]]
[[ $(cha_library_rows L "$internal" | cut -f4) == arcade-test.so ]]
[[ $(cha_library_rows E "$internal" | cut -f4) == $'z.zip\na.zip' ]]
[[ $(cha_library_rows G "$(cha_library_rows E "$internal" | head -n1 | cut -f3)" | cut -f5) =~ ^[a-f0-9]{64}$ ]]

bare='Catalogue-free list'
mkdir -p "$pack/roms/$bare"
printf 'original image\n' > "$pack/roms/$bare/image.zip"
cha_library_transaction cha_usb_copy_to_internal deadbeefdeadbeef0012 "$pack" "$bare"
[[ $(cha_library_rows E deadbeefdeadbeef0012 | cut -f4) == image.zip && ! -e $pack/$bare.txt ]]
bad='Broken list'
mkdir -p "$pack/roms/$bad"
printf 'A 0 B 1990 z.png missing.zip z.ogg 0 Missing game\n' > "$pack/$bad.txt"
if cha_library_transaction cha_usb_copy_to_internal deadbeefdeadbeef0013 "$pack" "$bad"; then exit 1; fi
[[ ! $(cha_library_title deadbeefdeadbeef0013) ]]
echo 'PASS whole-list arcade copy preserves catalogue order, core markers and BIOS and handles missing ROMs'
