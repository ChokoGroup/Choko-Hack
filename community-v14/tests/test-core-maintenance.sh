#!/usr/bin/env bash
set -euo pipefail
repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export CHA_ROOT="$work"
mkdir -p "$work"/{.choko/{patches,core-overrides,game-library},opt/capcom,run,mnt/USB/patches}
cp "$repo/windows-manager/bridge/core-maintenance.sh" "$work/opt/capcom/"
ln -s "$(command -v busybox)" "$work/.choko/busybox"
source "$repo/src/choko/choko-game-cores.lib.sh"
source "$repo/src/choko/choko-core-library.lib.sh"
cha_message() { printf '%s\n' "$1"; }
write_core() {
    printf '\177ELF\001\001\001\000\000\000\000\000\000\000\000\000\003\000\050\000retro_load_game\000retro_api_version\000%s' "$2" > "$1"
}
installed="$work/.choko/patches/updates.so"
incoming="$work/mnt/USB/patches/updates.so"
write_core "$installed" original
write_core "$incoming" updated
cp "$installed" "$work/original"
write_core "$work/.choko/patches/protected.so" default
printf 'device:protected.so\n' > "$work/.choko/core-overrides/device-default"
printf 'L\tmain\tMain carousel\tupdates.so\nE\tmain\tstock\tgame.zip\tdevice:updates.so\tfixture\n' > "$work/.choko/game-library/catalogue.tsv"

mode=cancel
cha_pick() {
    case "$1:$mode" in
        'updates.so already exists:cancel')
            [[ $2 == 0 && $3 == Cancel && $4 == Overwrite && $5 == Rename ]] || return 1
            CHA_PICK=0;;
        'updates.so already exists:overwrite'|'OVERWRITE CORE | Existing assignments will use the new version:overwrite') CHA_PICK=1;;
        'updates.so already exists:rename') CHA_PICK=2;;
        'REMOVE INSTALLED CORE:'*)
            [[ $3 == updates.so && "$#" == 3 ]] || return 1
            CHA_PICK=0;;
        'updates.so | '*':blocked')
            [[ $3 == Cancel && $4 == 'View dependencies' && "$#" == 4 ]] || return 1
            printf 'removal blocked\n'
            CHA_PICK=0;;
        'updates.so | '*':remove')
            [[ $3 == Cancel && $4 == 'Remove and use defaults' && $5 == 'View dependencies' ]] || return 1
            CHA_PICK=1;;
        'REMOVE CORE | Affected games may stop launching:remove') CHA_PICK=1;;
        *) return 1;;
    esac
}
cha_library_enter_name() { CHA_LIBRARY_NAME=renamed; }

cha_core_copy_usb_menu "$incoming" updates.so
cmp "$installed" "$work/original"
mode=rename
cha_core_copy_usb_menu "$incoming" updates.so
cmp "$work/.choko/patches/renamed.so" "$incoming"
cmp "$installed" "$work/original"
rm "$work/.choko/patches/renamed.so"
mode=overwrite
cha_core_copy_usb_menu "$incoming" updates.so
cmp "$installed" "$incoming"
[[ ! -e $work/.choko/core-replacement-backups && -z $(find "$work/.choko/patches" -name '.cha-overwrite.*' -print -quit) ]]
grep -q 'device:updates.so' "$work/.choko/game-library/catalogue.tsv"

printf 'game.zip\tdevice:updates.so\n' > "$work/mnt/USB/Games.cores.tsv"
mode=blocked
messages=$(cha_core_remove_menu)
[[ $messages == *'removal blocked'* && -f $installed ]]
rm "$work/mnt/USB/Games.cores.tsv"
mode=remove
messages=$(cha_core_remove_menu)
[[ $messages == *'Removed updates.so.'* ]]
[[ ! -e $installed && -f $work/.choko/patches/protected.so ]]
grep -Fxq $'L\tmain\tMain carousel\t-' "$work/.choko/game-library/catalogue.tsv"
grep -Fxq $'E\tmain\tstock\tgame.zip\t-\tfixture' "$work/.choko/game-library/catalogue.tsv"
[[ ! -e $work/.choko/core-removal-backups && -z $(find "$work/run" -name 'cha-core-removal.*' -print -quit) ]]
printf 'PASS USB core cancel, rename, verified overwrite, protected default, dependency block and fallback removal without archives\n'
