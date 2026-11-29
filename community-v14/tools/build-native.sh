#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
out=${1:-build}
mkdir -p "$out"
out=$(cd "$out" && pwd)
: "${CHA_SYSROOT:?Set CHA_SYSROOT to a local copy of the CHA 1.71 runtime libraries}"
cc=${CC:-arm-linux-gnueabihf-gcc}
readelf=${READELF:-arm-linux-gnueabihf-readelf}
dl="$CHA_SYSROOT/lib/libdl.so.2"
pthread="$CHA_SYSROOT/lib/libpthread.so.0"
test -r "$dl" && test -r "$pthread"
flags=(-marm -O2 -Wall -Wextra -Werror -Isrc/include -Isrc/frontend -Isrc/diagnostics)

module() {
    local name=$1
    shift
    "$cc" "${flags[@]}" -shared -fPIC "$@" "$dl" "$pthread" -o "$out/$name.so"
}

module badges src/frontend/badges.c src/frontend/modal-frontend.c src/frontend/service-input.c
module cha-carousel-prefs src/frontend/carousel-prefs.c
module cha-native-controls src/frontend/native-controls.c
module cha-quick-boot src/frontend/quick-boot.c
module cha-kms-handoff src/frontend/kms-handoff.c
module portrait src/frontend/portrait.c
module cha-performance-overlay src/diagnostics/performance-overlay.c src/diagnostics/overlay-telemetry.c
module perf src/diagnostics/perf.c
module router src/router/router.c
module cps3-options src/router/cps3-options.c
module memory-guard src/router/memory-guard.c
module cha-online-guard src/network/cha-online-guard.c
"$cc" "${flags[@]}" src/system/hotkeys.c src/include/link-guest.S "$dl" \
    -Wl,--wrap=__libc_start_main -o "$out/cha-system-hotkeys"
"$cc" "${flags[@]}" src/system/clear-display.c src/include/link-guest.S \
    -Wl,--wrap=__libc_start_main -o "$out/cha-clear-display"
"$cc" "${flags[@]}" src/frontend/list-mount.c src/include/link-guest.S \
    -Wl,--wrap=__libc_start_main -o "$out/cha-list-mount"

for file in "$out"/*.so "$out/cha-system-hotkeys" "$out/cha-clear-display" "$out/cha-list-mount"; do
    "$readelf" -h "$file" | grep -Eq 'Machine:[[:space:]]*ARM'
    "$readelf" --version-info "$file" |
        awk '/Name: GLIBC_[0-9]/ {version=$NF; for(i=1;i<=NF;i++) if($i ~ /^GLIBC_[0-9]/) version=$i;
             split(substr(version,7),v,"."); if (v[1]>2 || (v[1]==2 && v[2]>28)) { print "Unsupported ABI:",version; failed=1 }}
             END { exit failed }'
done
printf 'Built and checked ARM binaries in %s\n' "$out"
