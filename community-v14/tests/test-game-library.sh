#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo/src/choko/choko-game-cores.lib.sh"
. "$repo/src/choko/choko-core-library.lib.sh"
. "$repo/src/choko/choko-game-library.lib.sh"
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
CHA_ROOT=$root
cha_library_init
mkdir -p "$root"/{.choko,usr/share/roms,opt/capcom/assets/{games,options,sounds},run}
cp "$repo/src/choko/cha-original-16.txt" "$root/opt/capcom/cha-original-16.txt"
cp "$root/opt/capcom/cha-original-16.txt" "$root/opt/capcom/assets/games.txt"
while IFS=$'\t' read -r key _; do
    printf 'stock %s\n' "$key" > "$root/usr/share/roms/$key"
done < <(cha_core_games "$root/opt/capcom/cha-original-16.txt")
cp "$root/opt/capcom/assets/games.txt" "$root/factory-list"
pack="$root/mnt/CHA Choko Games Lists"
mkdir -p "$pack"/{roms/{Arcade,Variants},assets/{games,options/large,sounds/music/set2}}
printf 'A 1 B 1993 dino.png dino.zip dino.ogg 0 Cadillacs and Dinosaurs\n' > "$pack/Arcade.txt"
cp "$pack/Arcade.txt" "$pack/Variants.txt"
printf 'ROM one\n' > "$pack/roms/Arcade/dino.zip"
printf 'ROM two\n' > "$pack/roms/Variants/dino.zip"
printf 'BIOS\n' > "$pack/roms/Arcade/neogeo.zip"
cp "$pack/roms/Arcade/neogeo.zip" "$pack/roms/Variants/neogeo.zip"
printf 'Artwork\n' > "$pack/assets/games/dino.png"
printf 'Music\n' > "$pack/assets/sounds/music/set2/dino.ogg"
printf 'Controls\n' > "$pack/assets/options/large/dino.png"

extended=00000000000000000001
alternate=00000000000000000002
cha_library_transaction cha_library_capture_main
cha_library_transaction cha_library_duplicate main "$extended" 'Extended Collection'
cha_library_transaction cha_library_import "$extended" "$pack" Arcade dino.zip
cha_library_transaction cha_library_import "$extended" "$pack" Arcade dino.zip
[[ $(cha_library_catalogue "$extended" | wc -l) == 17 ]]
[[ $(cha_library_rows G | wc -l) == 1 ]]
if cha_library_transaction cha_library_import "$extended" "$pack" Variants dino.zip; then exit 1; else [[ $? == 3 ]]; fi
cha_library_transaction cha_library_new_list "$alternate" 'Other collection'
cha_library_transaction cha_library_import "$alternate" "$pack" Variants dino.zip
[[ $(cha_library_rows G | wc -l) == 2 ]]
[[ $(find "$CHA_LIBRARY/media" -type f | wc -l) == 3 ]]
[[ $(find "$CHA_LIBRARY/roms" -type f | wc -l) == 3 ]]
old=$(cha_library_row "$alternate" dino.zip)
if cha_library_transaction cha_library_replace "$alternate" dino.zip stale cha_library_transfer "$extended" "$alternate" dino.zip copy; then
    exit 1
else
    [[ $? == 3 ]]
fi
[[ $(cha_library_row "$alternate" dino.zip) == "$old" ]]
cha_library_transaction cha_library_replace "$alternate" dino.zip "$old" cha_library_transfer "$extended" "$alternate" dino.zip copy
[[ $(cha_library_row "$alternate" dino.zip | cut -f3) == "$(cha_library_row "$extended" dino.zip | cut -f3)" ]]
cha_library_transaction cha_library_replace "$alternate" dino.zip "$(cha_library_row "$alternate" dino.zip)" \
    cha_library_import "$alternate" "$pack" Variants dino.zip
cha_library_transaction cha_library_set_tag "$alternate" dino.zip 5 console-classic
cha_library_transaction cha_library_set_tag "$alternate" dino.zip 6 RPG
grep -Fxq $'dino.zip\tconsole-classic\tRPG\t1993' <(cha_library_metadata "$alternate" <(cha_library_catalogue "$alternate"))
cha_library_transaction cha_library_set_tag "$alternate" dino.zip 5 arcade-classic
grep -Fxq $'dino.zip\tarcade-classic\tRPG\t1993' <(cha_library_metadata "$alternate" <(cha_library_catalogue "$alternate"))
fallback_catalogue="$root/badge-fallbacks.txt"
cat > "$fallback_catalogue" <<'BADGES'
A 0 B 0000 unknown.png unknown.zip unknown.ogg 0 Unknown game
A 3 F 1999 sfiii3.png sfiii3.zip sfiii3.ogg 0 Third Strike
A 2 F 1997 vsav.png vsav.zip vsav.ogg 0 Vampire Savior
BADGES
fallback_tags=$(cha_library_metadata "$alternate" "$fallback_catalogue")
grep -Fxq $'unknown.zip\tarcade-classic\tBeat \047em up\t0000' <<< "$fallback_tags"
grep -Fxq $'sfiii3.zip\tcps3\tFighter\t1999' <<< "$fallback_tags"
if grep -Fq 'vsav.zip' <<< "$fallback_tags"; then exit 1; fi
echo 'PASS copied lists share sources and ROM variants deduplicate shared media'

cha_library_transaction cha_library_edit_field E "$extended" dino.zip 5 fbneo.so
(
    . "$repo/src/choko/choko-game-library-menu.lib.sh"
    folder=$(cha_core_device_dir)
    mkdir -p "$folder"
    printf 'retro_load_game retro_api_version\n' > "$folder/fbneo.so"
    cha_pick() { printf '%s\n' "$@"; return 1; }
    labels=$(cha_library_choose_rom "$extended") || :
    grep -Fxq 'Cadillacs and Dinosaurs [fbneo.so]' <<< "$labels"
    grep -Fxq '1944 The Loop Master [Built-in core]' <<< "$labels"
    labels=$(cha_library_core_menu "$extended" dino.zip 'Cadillacs and Dinosaurs')
    grep -Fxq 'Cadillacs and Dinosaurs | Current core [fbneo.so]' <<< "$labels"
    grep -Fxq 'Use list default [Built-in core]' <<< "$labels"
    rm -f -- "$folder/fbneo.so"
    labels=$(cha_library_choose_rom "$extended") || :
    grep -Fxq 'Cadillacs and Dinosaurs [Built-in core]' <<< "$labels"
    labels=$(cha_library_button_profile_menu "$extended" dino.zip)
    grep -Fxq 'BUTTON PROFILE | Current: Profile A' <<< "$labels"
    labels=$(cha_library_tag_menu "$extended" dino.zip system)
    grep -Fxq 'SYSTEM BADGE | Current: CP System (catalogue)' <<< "$labels"
    labels=$(cha_library_tag_menu "$extended" dino.zip genre)
    grep -Fxq "GENRE | Current: Beat 'em up (catalogue)" <<< "$labels"
    labels=$(cha_library_tag_menu "$alternate" dino.zip system)
    grep -Fxq 'SYSTEM BADGE | Current: Arcade Classic' <<< "$labels"
)
echo 'PASS game core, button profile and tag menus show current choices and catalogue defaults'
cha_library_transaction cha_library_set_button_profile "$extended" dino.zip C
if cha_library_transaction cha_library_set_button_profile "$extended" dino.zip F; then exit 1; fi
grep -Fxq 'C 1 B 1993 dino.png dino.zip dino.ogg 0 Cadillacs and Dinosaurs' <(cha_library_catalogue "$extended")
cha_library_transaction cha_library_set_tag "$extended" dino.zip 5 cps1
cha_library_transaction cha_library_set_tag "$extended" dino.zip 6 "Beat 'em up"
cha_library_transaction cha_library_transfer "$extended" main dino.zip copy
[[ $(cha_library_row main dino.zip | cut -f5) == fbneo.so ]]
grep -Fq 'C 1 B 1993 dino.png dino.zip' <(cha_library_catalogue main)
[[ $(cha_library_rows M main | cut -f5) == cps1 ]]
cha_library_transaction cha_library_edit_field L "$extended" '' 3 'New Extended Collection'
[[ $(cha_library_title "$extended") == 'New Extended Collection' ]]
cha_library_transaction cha_library_restore
[[ $(cha_library_catalogue main | wc -l) == 16 ]]
[[ $(cha_library_catalogue "$extended" | wc -l) == 17 ]]
[[ ! $(cha_library_rows M main) ]]
[[ $(find "$CHA_LIBRARY/backups" -name catalogue.tsv | wc -l) == 1 ]]
cmp "$root/opt/capcom/assets/games.txt" "$root/factory-list"
echo 'PASS copy preserves core, rename preserves identity and factory restore spares other lists'

view="$root/view"
mkdir -p "$view/base"
ln -s "$root/usr/share/roms" "$view/base/roms"
for folder in games sounds options; do ln -s "$root/opt/capcom/assets/$folder" "$view/base/$folder"; done
cha_library_view "$extended" "$view"
cmp "$view/roms/1944.zip" "$root/usr/share/roms/1944.zip"
cmp "$view/roms/dino.zip" "$pack/roms/Arcade/dino.zip"
cmp "$view/roms/neogeo.zip" "$pack/roms/Arcade/neogeo.zip"
grep -Fxq $'dino.zip\tfbneo.so' "$view/cores.tsv"

(
    CHA_ROOT="$root/portable-collection"
    cha_library_init
    pack="$CHA_ROOT/mnt/Complete Collection"
    setname='Original Collection'
    id=00000000000000000001
    view="$CHA_ROOT/view"
    mkdir -p "$pack/roms/$setname" "$pack/assets/sounds/music/set2" "$pack/patches" "$view"
    printf 'Genesis archive\n' > "$pack/roms/$setname/sonic.zip"
    printf 'Original track\n' > "$pack/assets/sounds/sonic.ogg"
    printf 'Alternate track\n' > "$pack/assets/sounds/music/set2/sonic.ogg"
    printf 'retro_load_game retro_api_version\n' > "$pack/patches/fbneo.so"
    printf 'A 0 P 1991 sonic.png md_sonic sonic.ogg 0 Sonic the Hedgehog\n' > "$pack/$setname.txt"
    printf 'M\tusb\t-\tmd_sonic\tmegadrive\tPlatformer\n' > "$pack/$setname.metadata.tsv"
    printf 'md_sonic\tusb:fbneo.so\n' > "$pack/$setname.cores.tsv"
    printf 'usb:fbneo.so\n' > "$pack/$setname.default-core"
    printf 'md_sonic\tportable_test_option\t1\n' > "$pack/$setname.core-options.tsv"
    cha_library_transaction cha_library_new_list "$id" "$setname"
    cha_library_transaction cha_library_import_complete "$id" "$pack" "$setname" sonic.zip
    [[ $(cha_library_rows L "$id" | cut -f4) == fbneo.so ]]
    cha_library_view "$id" "$view"
    cmp "$view/roms/sonic.zip" "$pack/roms/$setname/sonic.zip"
    grep -Fq ' md_sonic ' "$view/games.txt"
    grep -Fxq $'md_sonic\tmegadrive\tPlatformer\t1991' "$view/metadata.tsv"
    grep -Fxq $'md_sonic\tfbneo.so' "$view/cores.tsv"
    track=$(awk '{print $7}' "$view/games.txt")
    cmp "$view/sounds/$track" "$pack/assets/sounds/sonic.ogg"
    cmp "$view/sounds/music/set2/$track" "$pack/assets/sounds/music/set2/sonic.ogg"
    cha_library_rows O "$id" | cut -f4-6 > "$view/options.tsv"
    cha_core_config "$view/games.txt" "$view/cores.tsv" "$(cha_core_device_dir)" /run/default.so '' "$view/options.tsv" > "$view/routes.conf"
    grep -Fxq '[options:md_sonic]' "$view/routes.conf"
    grep -Fxq 'portable_test_option=1' "$view/routes.conf"
)
echo 'PASS prepared collection keeps Mega Drive archive names, tags, alternate music and core options'
grep -Fxq $'dino.zip\tcps1\tBeat \047em up\t1993' "$view/metadata.tsv"
mv "$pack" "$root/disconnected"
grep -Fq ' dino.zip ' "$view/games.txt"
[[ $(cat "$view/roms/dino.zip") == 'ROM one' ]]
[[ $(cat "$view/options/large/dino.png") == Controls ]]
echo 'PASS launcher exposes both factory and imported ROMs, core and diagrams without USB'

if [[ ${CHA_TEST_BIND_MOUNTS:-} == 1 ]]; then
    mkdir -p "$root/usr/share/roms/fba"
    printf 'factory high score\n' > "$root/usr/share/roms/fba/1944.hi"
    cha_library_launch "$extended"
    grep -Fq ' dino.zip ' "$root/opt/capcom/assets/games.txt"
    [[ $(cat "$root/usr/share/roms/dino.zip") == 'ROM one' ]]
    [[ $(cat "$root/usr/share/roms/fba/1944.hi") == 'factory high score' ]]
    printf 'new save\n' > "$root/usr/share/roms/fba/dino.hi"
    grep -Fxq $'dino.zip\tcps1\tBeat \047em up\t1993' "$root/run/cha-library-metadata.tsv"
    for path in games.txt options sounds games; do umount "$root/opt/capcom/assets/$path"; done
    umount "$root/usr/share/roms"
    for path in "$root"/run/cha-game-library.*/base/*; do umount "$path"; done
    cmp "$root/opt/capcom/assets/games.txt" "$root/factory-list"
    [[ $(cat "$CHA_LIBRARY/saves/$extended/fba/dino.hi") == 'new save' ]]
    echo 'PASS live bind-mount launch, persistent saves, metadata and intact factory catalogue'
    if [[ ${CHA_TEST_FACTORY_CORE:-} ]]; then
        slot="$root/usr/lib/libretro/fba_libretro.so"
        mkdir -p "${slot%/*}" "$root/.choko/patches" "$root/opt/capcom/core-router"
        cp -- "$CHA_TEST_FACTORY_CORE" "$slot"
        printf 'retro_load_game retro_api_version\n' > "$root/.choko/patches/alternate.so"
        touch "$root/opt/capcom/core-router/router.so"
        cha_library_transaction cha_library_edit_field L "$extended" '' 4 alternate.so
        cha_library_transaction cha_library_edit_field E "$extended" 1944.zip 5 factory
        cha_library_launch "$extended"
        active="$root/run/cha-game-cores"
        cmp "$root/run/cha-factory-fba.so" "$CHA_TEST_FACTORY_CORE"
        cmp "$active/default.so" "$root/.choko/patches/alternate.so"
        grep -Fxq '1944.zip=core0' "$active/routes.conf"
        grep -Fxq "core0=$root/run/cha-factory-fba.so" "$active/routes.conf"
        umount "$slot" "$active/default.so" "$slot" "$root/run/cha-factory-fba.so"
        for path in games.txt options sounds games; do umount "$root/opt/capcom/assets/$path"; done
        umount "$root/usr/share/roms"
        for path in "$root"/run/cha-game-library.*/base/*; do
            if mountpoint -q "$path"; then umount "$path"; fi
        done
        cha_library_transaction cha_library_edit_field L "$extended" '' 4 -
        cha_library_transaction cha_library_edit_field E "$extended" 1944.zip 5 -
        echo 'PASS factory FBA override survives mounting a different list default'
    fi
fi

cha_library_transaction cha_library_transfer "$extended" main dino.zip move
[[ ! $(cha_library_row "$extended" dino.zip) ]]
ref=$(cha_library_row main dino.zip | cut -f3)
if cha_library_transaction cha_library_delete "$ref" ''; then exit 1; else [[ $? == 3 ]]; fi
[[ $(cha_library_delete_bytes "$ref") -eq 8 ]]
cha_library_transaction cha_library_delete "$ref" "$(cha_library_row main dino.zip)"
[[ ! $(cha_library_row main dino.zip) ]]
[[ $(find "$CHA_LIBRARY/media" -type f | wc -l) == 3 ]]
[[ $(find "$CHA_LIBRARY/roms" -type f | wc -l) == 2 ]]
cha_library_transaction cha_library_remove_entries "$alternate" dino.zip
ref=$(cha_library_rows G | cut -f2)
[[ $(find "$CHA_LIBRARY/roms" -type f | wc -l) == 2 ]]
cha_library_transaction cha_library_add_stored "$extended" "$ref"
cha_library_transaction cha_library_delete "$ref" "$(cha_library_row "$extended" dino.zip)"
[[ -z $(find "$CHA_LIBRARY/roms" "$CHA_LIBRARY/media" -type f -print -quit) ]]
[[ $(cat "$root/usr/share/roms/1944.zip") == 'stock 1944.zip' ]]
echo 'PASS move, stale deletion guard, orphan reuse, shared media/BIOS protection, exclusive file removal'

legacy='CPS-3 Internal Trial'
legacy_id=$(cha_library_legacy_id "$legacy")
mkdir -p "$root/usr/share/roms/$legacy"
cp "$root/disconnected/Arcade.txt" "$root/.choko/$legacy.txt"
cp "$root/disconnected/roms/Arcade/dino.zip" "$root/usr/share/roms/$legacy/"
cha_library_transaction cha_library_capture_legacy "$legacy_id" "$legacy"
cha_library_transaction cha_library_edit_field L "$legacy_id" '' 3 'Updated Trial'
entry='"/.choko/usb_exec.sh" "CPS-3 Internal Trial"'
_array_menu_lists_names=('Main carousel' "$legacy")
_array_menu_lists_exec_paths=('""' "$entry")
declare -A _cha_library_list_ids=()
_var_lenght_of_menu_lists_names=20
cha_library_append_menu
[[ ${_array_menu_lists_names[1]} == 'Updated Trial' ]]
[[ ${_array_menu_lists_exec_paths[1]} == "$entry" ]]
[[ ${_cha_library_list_ids[$entry]} == "$legacy_id" ]]
echo 'PASS legacy list rename preserves its existing boot-menu key'

other_legacy='Another old list'
other_id=$(cha_library_legacy_id "$other_legacy")
mkdir -p "$root/usr/share/roms/$other_legacy" "$root/.choko/assets/games"
cp "$root/.choko/$legacy.txt" "$root/.choko/$other_legacy.txt"
cp "$root/usr/share/roms/$legacy/dino.zip" "$root/usr/share/roms/$other_legacy/"
printf 'shared legacy art\n' > "$root/.choko/assets/games/dino.png"
cha_library_transaction cha_library_transfer "$legacy_id" "$extended" dino.zip copy
cha_library_transaction cha_library_delete_list "$legacy_id"
cha_library_list_deleted "$legacy_id"
[[ ! $(cha_library_title "$legacy_id") && -s $root/usr/share/roms/$legacy/dino.zip ]]
[[ $(cha_library_row "$extended" dino.zip) ]]
refs=$(cha_library_legacy_refs "$legacy" dino.zip)
cha_library_transaction cha_library_delete_legacy "$legacy" dino.zip "$refs" "$root/.choko/$legacy.txt"
[[ ! $(cha_library_row "$extended" dino.zip) && ! -e $root/usr/share/roms/$legacy/dino.zip ]]
[[ -s $root/.choko/assets/games/dino.png && -s $root/usr/share/roms/$other_legacy/dino.zip ]]
cha_library_transaction cha_library_capture_legacy "$other_id" "$other_legacy"
refs=$(cha_library_legacy_refs "$other_legacy" dino.zip)
cha_library_transaction cha_library_delete_legacy "$other_legacy" dino.zip "$refs" "$root/.choko/$other_legacy.txt"
[[ ! -e $root/.choko/assets/games/dino.png && -s $root/usr/share/roms/1944.zip ]]
echo 'PASS deleting old lists keeps their ROMs, and legacy storage deletion retains media still in use'

migration='Legacy migration trial'
migration_id=$(cha_library_legacy_id "$migration")
migration_copy=00000000000000000003
old_folder="$root/usr/share/roms/$migration"
mkdir -p "$old_folder/fba" "$root/.choko/assets/games"
cp "$root/disconnected/Arcade.txt" "$root/.choko/$migration.txt"
cp "$root/disconnected/roms/Arcade/dino.zip" "$old_folder/dino.zip"
cp "$root/disconnected/roms/Arcade/neogeo.zip" "$old_folder/neogeo.zip"
printf 'parent ROM\n' > "$old_folder/parent.zip"
printf 'old high score\n' > "$old_folder/fba/dino.hi"
mkdir -p "$old_folder/fba/states" "$CHA_LIBRARY/saves/$migration_id/fba/states"
printf 'older state\n' > "$old_folder/fba/states/dino.state"
printf 'newer state\n' > "$CHA_LIBRARY/saves/$migration_id/fba/states/dino.state"
printf 'second state\n' > "$old_folder/fba/states/dino-2.state"
printf 'loose save\n' > "$old_folder/dino.nv"
printf 'legacy artwork\n' > "$root/.choko/assets/games/dino.png"
cha_library_transaction cha_library_import "$alternate" "$root/disconnected" Arcade dino.zip
cha_library_transaction cha_library_capture_legacy "$migration_id" "$migration"
cha_library_transaction cha_library_edit_field E "$migration_id" dino.zip 5 fbneo.so
cha_library_transaction cha_library_set_button_profile "$migration_id" dino.zip E
cha_library_transaction cha_library_set_tag "$migration_id" dino.zip 5 cps1
cha_library_transaction cha_library_duplicate "$migration_id" "$migration_copy" 'Legacy duplicate'
cha_library_transaction cha_library_migrate_legacy "$migration"
cha_library_transaction cha_library_migrate_legacy "$migration"
ref=$(cha_library_row "$migration_id" dino.zip | cut -f3)
[[ $(cha_library_row "$migration_copy" dino.zip | cut -f3) == "$ref" ]]
[[ $(cha_library_row "$migration_id" dino.zip | cut -f5) == fbneo.so ]]
grep -Fq 'E 1 B 1993 dino.png dino.zip' <(cha_library_catalogue "$migration_id")
[[ $(cha_library_rows M "$migration_id" | cut -f3,5) == "$ref"$'\tcps1' ]]
[[ $(find "$CHA_LIBRARY/roms" -type f | wc -l) == 3 ]]
[[ -f $old_folder/dino.zip && -f $old_folder/parent.zip ]]
[[ $(cat "$CHA_LIBRARY/saves/$migration_id/fba/dino.hi") == 'old high score' ]]
[[ $(cat "$CHA_LIBRARY/saves/$migration_id/fba/states/dino.state") == 'newer state' ]]
[[ $(cat "$CHA_LIBRARY/saves/$migration_id/fba/states/dino-2.state") == 'second state' ]]
[[ $(cat "$CHA_LIBRARY/saves/$migration_id/dino.nv") == 'loose save' ]]
printf 'unverified\n' > "$old_folder/unverified.zip"
if cha_library_transaction cha_library_prepare_release "$migration"; then exit 1; fi
[[ -f $old_folder/dino.zip ]]
rm -f -- "$old_folder/unverified.zip"
cha_library_transaction cha_library_prepare_release "$migration"
[[ ! -e $old_folder/dino.zip && ! -e $old_folder/parent.zip && ! -e $old_folder/neogeo.zip ]]
[[ -s $old_folder/fba/dino.hi ]]
_array_menu_lists_names=('Main carousel')
_array_menu_lists_exec_paths=('""')
_cha_library_list_ids=()
cha_library_append_menu
entry='"/.choko/usb_exec.sh" "Legacy migration trial"'
[[ ${_cha_library_list_ids[$entry]} == "$migration_id" ]]
view2="$root/migrated-view"
mkdir -p "$view2/base"
ln -s "$root/usr/share/roms" "$view2/base/roms"
for folder in games sounds options; do ln -s "$root/opt/capcom/assets/$folder" "$view2/base/$folder"; done
cha_library_view "$migration_id" "$view2"
[[ $(cat "$view2/roms/dino.zip") == 'ROM one' && $(cat "$view2/roms/parent.zip") == 'parent ROM' ]]
[[ $(cat "$view2/games/$ref.png") == 'legacy artwork' ]]
grep -Fxq $'dino.zip\tfbneo.so' "$view2/cores.tsv"
refs=$(cha_library_rows E | awk -F '\t' -v r="$ref" '$3==r')
cha_library_transaction cha_library_delete "$ref" "$refs"
[[ $(find "$CHA_LIBRARY/roms" -type f | wc -l) == 2 ]]
echo 'PASS migration deduplicates ROM bytes, carries media, cores, lists and saves, keeps support ROMs, and releases only verified originals'

source_id=00000000000000000090
target_id=00000000000000000091
pack=$root/disconnected
cha_library_transaction cha_library_new_list "$source_id" 'Merge source' fbneo.so
cha_library_transaction cha_library_new_list "$target_id" 'Merge target' factory
cha_library_transaction cha_library_import "$source_id" "$pack" Arcade dino.zip
cha_library_transaction cha_library_import "$target_id" "$pack" Variants dino.zip
printf 'Unique game\n' > "$pack/roms/Arcade/mslug3.zip"
cha_library_transaction cha_library_import "$source_id" "$pack" Arcade mslug3.zip
cha_library_transaction cha_library_edit_field E "$source_id" mslug3.zip 5 fbneo.so
cha_library_transaction cha_library_set_tag "$source_id" mslug3.zip 5 neogeo
source_rows=$(cha_library_rows E "$source_id")
target_dino=$(cha_library_row "$target_id" dino.zip)
plan=$(cha_library_merge_plan "$source_id" "$target_id")
grep -q $'^conflict\tdino.zip\t' <<< "$plan"
grep -q $'^new\tmslug3.zip\tfbneo.so\t' <<< "$plan"
if cha_library_transaction cha_library_merge "$source_id" "$target_id" keep stale; then exit 1; else [[ $? == 3 ]]; fi
cha_library_transaction cha_library_merge "$source_id" "$target_id" keep "$plan"
[[ $(cha_library_row "$target_id" dino.zip) == "$target_dino" ]]
[[ $(cha_library_row "$target_id" mslug3.zip | cut -f5) == fbneo.so ]]
[[ $(cha_library_rows M "$target_id" | cut -f5) == neogeo ]]
[[ $(cha_library_rows E "$source_id") == "$source_rows" ]]
[[ $(cha_library_rows L "$target_id" | cut -f4) == factory ]]
plan=$(cha_library_merge_plan "$source_id" "$target_id")
cha_library_transaction cha_library_merge "$source_id" "$target_id" source "$plan"
[[ $(cha_library_row "$target_id" dino.zip | cut -f3) == "$(cha_library_row "$source_id" dino.zip | cut -f3)" ]]
[[ $(cha_library_rows E "$target_id" | cut -f4) == $'dino.zip\nmslug3.zip' ]]
echo 'PASS bulk merge handles duplicate choices, retains order and copies per-game cores and tags'

mkdir -p "$root/usb"
python3 - "$root/usb/neogeo.zip" <<'PY'
import sys
import zipfile
with zipfile.ZipFile(sys.argv[1], "w") as archive:
    archive.writestr("test-bios", b"local test data")
PY
unzip() {
    [[ $1 == -p ]] || return 1
    python3 -m zipfile -t "$2"
}
cha_library_transaction cha_library_set_bios "$target_id" "$root/usb/neogeo.zip"
printf 'bad archive' > "$root/usb/neogeo.zip"
if cha_library_transaction cha_library_set_bios "$target_id" "$root/usb/neogeo.zip"; then exit 1; fi
cp "$(cha_library_bios_override "$target_id")" "$root/usb/neogeo.zip"
view3="$root/bios-view"
mkdir -p "$view3/base"
ln -s "$root/usr/share/roms" "$view3/base/roms"
for folder in games sounds options; do ln -s "$root/opt/capcom/assets/$folder" "$view3/base/$folder"; done
cha_library_view "$target_id" "$view3"
cmp "$view3/roms/neogeo.zip" "$root/usb/neogeo.zip"
[[ ! $(cha_library_rows B "$source_id") ]]
cha_library_transaction cha_library_clear_bios "$target_id"
[[ ! $(cha_library_rows B "$target_id") ]]
echo 'PASS BIOS repair uses the USB archive locally and leaves the source list alone'
