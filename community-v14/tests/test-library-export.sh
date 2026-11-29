#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
for lib in game-cores core-library game-library usb-library game-library-menu library-export; do
  . "$repo/src/choko/choko-$lib.lib.sh"
done
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
inactive_root=$work/emmc
mkdir -p "$inactive_root/.choko/game-library"
CHA_ROOT=$inactive_root
cha_library_init
printf 'L\tmain\tOriginal eMMC list\t-\n' > "$CHA_LIBRARY_STATE"
cp -a "$inactive_root" "$work/emmc-before"
CHA_ROOT=$work/sd
cha_library_init
mkdir -p "$CHA_ROOT"/{mnt,run,usr/share/roms,opt/capcom/assets/{games,sounds,options},.choko/{patches,game-library/{roms,media}}}
cp "$repo/windows-manager/assets/usb_exec.sh" "$CHA_ROOT/opt/capcom/cha-usb-export-launcher.sh"
[[ ! -e $CHA_ROOT/.choko/usb_exec.sh ]]
printf 'A 2 S 2000 stock.png stock.zip stock.ogg 0 Original game\n' > "$CHA_ROOT/opt/capcom/assets/games.txt"
printf 'stock ROM\n' > "$CHA_ROOT/usr/share/roms/stock.zip"
printf 'stock artwork\n' > "$CHA_ROOT/opt/capcom/assets/games/stock.png"
printf 'custom emulator\n' > "$CHA_ROOT/.choko/patches/custom.so"
cha_core_available() { [[ -s $1 && ! -L $1 ]]; }
cha_core_publish() { printf '%s\n' "$3"; }

source="$CHA_ROOT/mnt/Fixture"
mkdir -p "$source"/{roms/Arcade,assets/{games,sounds/music/set2,options/large}}
touch "$source/usb_exec.sh"
printf 'B 1 P 1993 game.png game.zip game.ogg 0 A game\n' > "$source/Arcade.txt"
printf 'ROM\n' > "$source/roms/Arcade/game.zip"
printf 'BIOS\n' > "$source/roms/Arcade/neogeo.zip"
printf 'parent\n' > "$source/roms/Arcade/parent.zip"
printf 'neogeo.zip\nparent.zip\n' > "$source/Arcade.support-roms.txt"
printf 'art\n' > "$source/assets/games/game.png"
printf 'primary\n' > "$source/assets/sounds/game.ogg"
printf 'alternate\n' > "$source/assets/sounds/music/set2/game.ogg"
printf 'controls\n' > "$source/assets/options/game.png"
printf 'large\n' > "$source/assets/options/large/game.png"
printf 'M\tusb\tusb\tgame.zip\tcps1\tPlatformer\n' > "$source/Arcade.metadata.tsv"
printf 'game.zip\tdevice:custom.so\n' > "$source/Arcade.cores.tsv"
printf 'game.zip\tframeskip\t1\n' > "$source/Arcade.core-options.tsv"
printf 'device:custom.so\n' > "$source/Arcade.default-core"
id=aaaaaaaaaaaaaaaaaaaa
cha_library_transaction cha_usb_copy_to_internal "$id" "$source" Arcade
[[ $CHA_LIBRARY == "$work/sd/.choko/game-library" ]]
[[ $(cha_library_title "$id") == Arcade ]]
rom_hash=$(sha256sum "$source/roms/Arcade/game.zip")
art_hash=$(sha256sum "$source/assets/games/game.png")
cmp "$source/roms/Arcade/game.zip" "$CHA_LIBRARY/roms/${rom_hash%% *}"
cmp "$source/assets/games/game.png" "$CHA_LIBRARY/media/${art_hash%% *}"
before=$(sha256sum "$CHA_LIBRARY_STATE")
single="$CHA_ROOT/mnt/$(cha_library_export_usb "$CHA_ROOT/mnt" one 1)"
[[ -s $single/usb_exec.sh && $(cat "$single/Arcade.default-core") == usb:custom.so ]]
cmp "$repo/windows-manager/assets/usb_exec.sh" "$single/usb_exec.sh"
cmp "$source/roms/Arcade/game.zip" "$single/roms/Arcade/game.zip"
cmp "$source/roms/Arcade/neogeo.zip" "$single/roms/Arcade/neogeo.zip"
cmp "$source/roms/Arcade/parent.zip" "$single/roms/Arcade/parent.zip"
cmp "$source/assets/options/large/game.png" "$single/assets/options/large/game.png"
grep -Fxq $'game.zip\tusb:custom.so' "$single/Arcade.cores.tsv"
grep -Fxq $'game.zip\tframeskip\t1' "$single/Arcade.core-options.tsv"
art=$(awk '{print $5}' "$single/Arcade.txt")
music=$(awk '{print $7}' "$single/Arcade.txt")
cmp "$source/assets/games/game.png" "$single/assets/games/$art"
cmp "$source/assets/sounds/game.ogg" "$single/assets/sounds/$music"
cmp "$source/assets/sounds/music/set2/game.ogg" "$single/assets/sounds/music/set2/$music"
[[ $(cha_list_rom_keys "$single/roms/Arcade") == game.zip ]]
all="$CHA_ROOT/mnt/$(cha_library_export_usb "$CHA_ROOT/mnt" all 0)"
[[ -s $all/README.txt && -s $all/Arcade/Arcade.txt && -s $all/Main\ carousel/Main\ carousel.txt ]]
[[ $(sha256sum "$CHA_LIBRARY_STATE") == "$before" ]]
cha_library_transaction cha_library_set_tag "$id" game.zip 6 Shooter
cha_library_transaction cha_library_delete_list "$id"
restored=bbbbbbbbbbbbbbbbbbbb
cha_library_transaction cha_usb_copy_to_internal "$restored" "$single" Arcade
[[ $(cha_library_rows L "$restored" | cut -f4) == custom.so ]]
[[ $(cha_library_rows M "$restored" | cut -f6) == Platformer ]]
[[ $(cha_library_rows D "export-$restored" | cut -f3) == parent.zip ]]
mv "$CHA_ROOT/.choko/patches/custom.so" "$CHA_ROOT/.choko/patches/custom.disabled"
if cha_library_export_usb "$CHA_ROOT/mnt" all 0; then exit 1; fi
[[ $(find "$CHA_ROOT/mnt" -maxdepth 1 -name 'CHA Export *' | wc -l) == 2 ]]
[[ ! $(find "$CHA_ROOT/mnt" -name '.cha-export-incomplete.*' -print) ]]
diff -r -- "$work/emmc-before" "$inactive_root"
CHA_ROOT=$inactive_root
cha_library_init
[[ $(cha_library_title main) == 'Original eMMC list' && ! $(cha_library_title "$restored") ]]
echo 'PASS USB import follows the active system root and leaves the other library unchanged'
echo 'PASS internal-to-USB single/all exports, dependencies, copied cores, restore and failed-export cleanup'
