#!/bin/bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
export CHA_ROOT=$fixture
source src/choko/choko-game-cores.lib.sh
source src/choko/choko-core-library.lib.sh
source src/choko/choko-game-library.lib.sh
source src/choko/choko-usb-library.lib.sh
source src/choko/choko-game-library-menu.lib.sh

pack=$CHA_ROOT/mnt/Retro
list='SNES collection'
roms=$pack/roms/$list
device=$(cha_core_device_dir)
mkdir -p "$roms" "$pack/assets/games" "$pack/assets/sounds/music/set2" "$device" "$CHA_ROOT/run"
printf '#!/bin/sh\nexit 202\n' > "$pack/usb_exec.sh"
printf 'retro_load_game retro_api_version\n' > "$device/snes-test.so"
printf 'retro_load_game retro_api_version\n' > "$device/snes-other.so"
printf 'dkc test image\n' > "$roms/dkc.sfc"
printf 'second test image\n' > "$roms/another_game.SMC"
printf 'space in filename\n' > "$roms/do not include.sfc"
printf 'art\n' > "$pack/assets/games/dkc.png"
printf 'music\n' > "$pack/assets/sounds/music/set2/dkc.ogg"
printf 'M\tusb\t-\tdkc.sfc\tconsole-classic\tPlatformer\n' > "$pack/$list.metadata.tsv"
printf 'device:snes-test.so\n' > "$pack/$list.default-core"
printf 'dkc.sfc\tdevice:snes-other.so\n' > "$pack/$list.cores.tsv"

cha_usb_has_raw_snes "$roms"
[[ $(cha_list_rom_keys "$roms" | LC_ALL=C sort) == $'another_game.SMC\ndkc.sfc' ]]
cha_list_add_new_roms "$pack" "$list"
grep -q 'another_game.SMC .* another game$' "$pack/$list.txt"
[[ $(wc -l < "$pack/$list.txt") == 2 ]]
sed -i 's/0 dkc$/0 Donkey Kong Country/' "$pack/$list.txt"
cha_list_add_new_roms "$pack" "$list"
grep -q 'Donkey Kong Country$' "$pack/$list.txt"
[[ $(wc -l < "$pack/$list.txt") == 2 ]]

cha_library_init
id=15935715935715935712
cha_library_transaction cha_library_new_list "$id" 'SNES test'
cha_library_transaction cha_library_import_complete "$id" "$pack" "$list" dkc.sfc another_game.SMC
[[ $(cha_library_rows L "$id" | cut -f4) == snes-test.so ]]
[[ $(cha_library_rows E "$id" | cut -f4,5) == $'dkc.sfc\tsnes-other.so\nanother_game.smc\t-' ]]
[[ ! -f $CHA_ROOT/.choko/core-overrides/device-default ]]
view=$fixture/view
mkdir -p "$view/base/"{roms,games,sounds,options}
cha_library_view "$id" "$view"
[[ -s $view/roms/dkc.sfc && -s $view/roms/another_game.smc ]]
grep -q $'^dkc.sfc\tconsole-classic\tPlatformer\t' "$view/metadata.tsv"
grep -q $'^another_game.smc\tconsole-classic\t' "$view/metadata.tsv"
cha_library_prepare_saves "$id" "$view" "$fixture/saves"
[[ -s $fixture/saves/dkc.sfc && -s $fixture/saves/another_game.smc ]]
printf 'retain saves\n' > "$fixture/saves/dkc.srm"
cha_library_prepare_saves "$id" "$view" "$fixture/saves"
[[ $(cat "$fixture/saves/dkc.srm") == 'retain saves' ]]

assets=$fixture/opt/capcom/assets
mkdir -p "$assets/"{games,options,sounds} "$fixture/usr/"{share/roms,lib/libretro}
printf 'Base artwork\n' > "$assets/games/generic.png"
printf 'Base silence\n' > "$assets/sounds/silent.ogg"
printf 'Factory list\n' > "$assets/games.txt"
printf 'Factory core\n' > "$fixture/usr/lib/libretro/fba_libretro.so"
cha_core_activate() { printf '%s\n' "$@" > "$fixture/activation"; }
mount() {
    [[ $1 == --bind ]] || return 1
    printf '%s\n' "$2:$3" >> "$fixture/mounts"
    if [[ $3 == */base/* ]]; then cp -a -- "$2/." "$3"; fi
}
umount() { :; }
cha_usb_launch_raw "$pack" "$list" "$device/snes-test.so"
grep -Fq "$device/snes-test.so:$fixture/usr/lib/libretro/fba_libretro.so" "$fixture/mounts"
grep -Fq "$roms:$fixture/usr/share/roms" "$fixture/mounts"
grep -Fxq "$pack/$list.cores.tsv" "$fixture/activation"
mounted_list=$(head -n1 "$fixture/activation")
grep -q 'generic.png another_game.SMC silent.ogg' "$mounted_list"
grep -q 'dkc.png dkc.sfc dkc.ogg' "$mounted_list"
grep -q $'^dkc.sfc\tconsole-classic\tPlatformer\t' "$fixture/run/cha-library-metadata.tsv"
if cha_usb_launch_raw "$pack" "$list" '' >/dev/null 2>&1; then
    echo 'A raw game without a core selection was allowed to launch.' >&2; exit 1
fi
printf 'PASS raw discovery, catalogue refresh, USB selection and routing, internal import and save preservation\n'

# Copying starts from the USB list, uses its visible name, and keeps order/tag sidecars.
state=$(cha_usb_state "$pack" "$list")
mkdir -p "$state"
printf 'SNES Collection (Managed)\n' > "$state/title"
printf 'dkc.sfc\tsnes_sound\tenabled\n' > "$pack/$list.core-options.tsv"
cha_usb_exclude_game "$pack" "$list" another_game.SMC
copy=a5935715935715935713
cha_library_transaction cha_usb_copy_to_internal "$copy" "$pack" "$list"
[[ $(cha_library_title "$copy") == 'SNES Collection (Managed)' ]]
[[ $(cha_library_rows E "$copy" | cut -f4,5) == $'dkc.sfc\tsnes-other.so' ]]
[[ $(cha_library_rows L "$copy" | cut -f4) == snes-test.so ]]
[[ $(cha_library_rows O "$copy" | cut -f4-6) == $'dkc.sfc\tsnes_sound\tenabled' ]]
before=$(sha256sum "$CHA_LIBRARY_STATE")
if cha_library_transaction cha_usb_copy_to_internal a5935715935715935714 "$pack" "$list"; then
    exit 1
else
    [[ $? == 3 ]]
fi
[[ $(sha256sum "$CHA_LIBRARY_STATE") == "$before" ]]
[[ -s "$roms/another_game.SMC" && -s "$pack/$list.txt" ]]

printf 'SNES alternate artwork\n' > "$state/title"
printf 'alternate art\n' > "$pack/assets/games/dkc.png"
variant=a5935715935715935715
cha_library_transaction cha_usb_copy_to_internal "$variant" "$pack" "$list"
first_ref=$(cha_library_rows E "$copy" | cut -f3)
second_ref=$(cha_library_rows E "$variant" | cut -f3)
[[ $first_ref != "$second_ref" ]]
[[ $(cha_library_rows G "$first_ref" | cut -f4) == "$(cha_library_rows G "$second_ref" | cut -f4)" ]]
[[ $(cha_library_rows G "$first_ref" | cut -f6) != "$(cha_library_rows G "$second_ref" | cut -f6)" ]]
[[ ! -f $CHA_ROOT/.choko/core-overrides/device-default ]]
printf 'SNES missing core\n' > "$state/title"
printf 'device:missing.so\n' > "$pack/$list.default-core"
if cha_library_transaction cha_usb_copy_to_internal a5935715935715935716 "$pack" "$list"; then exit 1; else [[ $? == 4 ]]; fi
[[ -z $(cha_library_title a5935715935715935716) ]]
printf 'PASS whole USB list retains its name, visible membership, metadata, cores and media without overwriting\n'
