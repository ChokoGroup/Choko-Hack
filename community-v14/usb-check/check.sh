#!/bin/sh
# Read-only compatibility check. The optional root is for VM fixtures.
set -eu

root=${1:-/}
root=${root%/}
boot=${2:-"$root/boot"}
startup="$root/etc/init.d/S20usbcheck"
frontend="$root/opt/capcom/capcom"
catalogue="$root/opt/capcom/assets/games.txt"

pinned_version=13.3.0
stock_startup=83c6db05c5b9f11c976bc34fe1d203d7063c00f5cadd3d9b1e62f4d48610fd6f
development_startup=ea319fb86016830e96ca86cee22833b38ecf4083d864516890ef273b5396c349
xinput_startup=f9991c79652c4776746564edf49a4fede7cc871b6b0a9584bc77bdd4dbce342d
supported_frontend=6c949a00d328c0fdd509b50aaa59d7845e8f2772e6060bfff9a1bf150f8f5a75
supported_xinput_kernel=d1d35fde176e2c6f3462936742f3fb4550a07a746c6a2238da319f12a47e67e2
factory_kernel=de3c3a02a6a5e07075968ea3810a1df8e922810849486d67d1a414599d46b016
folder=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

printf '\n  CHA COMMUNITY UPDATE CHECK\n\n'
if [ ! -r "$frontend" ] || ! command -v sha256sum >/dev/null 2>&1; then
    printf '%s\n' '  The Capcom program or its checksum tool is unavailable.'
    exit 11
fi

# Read the version assignment as text. Never source the startup file.
version=
if [ -r "$startup" ]; then
    version=$(sed -n 's/^export CHOKOVERSION="\([0-9][0-9.]*\)"$/\1/p' "$startup")
fi
printf '  Choko version: %s\n' "${version:-unknown}"
if [ -r "$catalogue" ]; then
    count=$(awk 'NF { count++ } END { print count+0 }' "$catalogue")
    printf '  Games in the built-in list: %s\n' "$count"
fi
free_kib=$(df -Pk "${root:-/}" | awk 'END { print $4 }')
case "$free_kib" in
    ''|*[!0-9]*) ;;
    *) printf '  Free internal storage: %s MiB\n' "$((free_kib / 1024))";;
esac

hash=$(sha256sum < "$frontend")
hash=${hash%% *}
if [ "$hash" != "$supported_frontend" ]; then
    printf '%s\n' '  The Capcom program differs from the verified 1.71 build.'
    exit 13
fi
printf '%s\n' '  Capcom frontend: recognized 1.71 build'

kernel_verified=0
if [ -r "$boot/zImage" ] && kernel_hash=$(sha256sum < "$boot/zImage"); then
    case "${kernel_hash%% *}" in
        "$supported_xinput_kernel"|"$factory_kernel")
            kernel_verified=1
            printf '%s\n' '  Installer: verified kernel image recognized.';;
        *) printf '%s\n' '  Installer: unrecognized kernel image.';;
    esac
else
    printf '%s\n' '  Installer: kernel image unavailable for verification.'
fi

if [ ! -e "$startup" ] && [ ! -L "$startup" ]; then
    if [ "$kernel_verified" = 1 ] && [ ! -e "$root/.choko" ] && [ ! -L "$root/.choko" ] &&
        [ -r "$boot/boot.scr" ] && [ -r "$boot/sun8i-h3-orangepi-pc.dtb" ]; then
        printf '%s\n' '  Route: first install candidate. Verify the board and backup before FEL bootstrap.'
        exit 0
    fi
    printf '%s\n' '  Factory layout could not be verified. Inspect the boot and root partitions.'
    exit 10
fi
if [ "$version" != "$pinned_version" ]; then
    printf '%s\n' '  This version is outside the v13.3.0 evaluation.'
    exit 12
fi
if [ -e "$root/.choko/runafterupdate" ]; then
    printf '%s\n' '  Choko setup is pending. Boot normally and rerun the check.'
    exit 15
fi

hash=$(sha256sum < "$startup")
hash=${hash%% *}
case "$hash" in
    "$stock_startup") printf '%s\n' '  Route: upgrade from upstream Choko v13.3.0.';;
    "$development_startup") printf '%s\n' '  Result: development layout recognized. Migrate separately.';;
    "$xinput_startup") printf '%s\n' '  Result: XInput development layout recognized. Migrate separately.';;
    *)
        if normalized=$(awk -v mode=normalize -f "$folder/legacy-settings.awk" "$startup"); then
            hash=$(printf '%s\n' "$normalized" | sha256sum)
            hash=${hash%% *}
            if [ "$hash" = "$stock_startup" ]; then
                printf '%s\n' '  Route: upgrade from upstream Choko v13.3.0 with saved preferences.'
                exit 0
            fi
        fi
        printf '%s\n' '  Result: startup differs. This customization needs migration review.'
        exit 14;;
esac
