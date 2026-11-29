#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
    printf '%s\n' 'Usage: tools/build-xinput.sh CHA_ZIMAGE RAW_GADGET_BUILD_DIR [OUTPUT_DIR]' >&2
    exit 2
fi
repo=$(cd "$(dirname "$0")/.." && pwd)
kernel=$(sha256sum < "$1")
case "${kernel%% *}" in
    d1d35fde176e2c6f3462936742f3fb4550a07a746c6a2238da319f12a47e67e2|\
    de3c3a02a6a5e07075968ea3810a1df8e922810849486d67d1a414599d46b016) ;;
    *) printf '%s\n' 'The supplied kernel differs from the verified CHA kernels.' >&2; exit 1 ;;
esac

module=$2/raw_gadget.ko
test -r "$2/raw_gadget.h" && test -r "$module"
cc=${CC:-arm-linux-gnueabihf-gcc}
readelf=${READELF:-arm-linux-gnueabihf-readelf}
out=${3:-build/xinput-root}
working=$(mktemp -d)
trap 'rm -f "$working/cha-xinput"; rmdir "$working"' EXIT

"$readelf" -h "$module" | grep -E 'Machine:[[:space:]]*ARM' >/dev/null
"$readelf" -p .modinfo "$module" | grep -F 'vermagic=5.0.0 SMP mod_unload ARMv7 p2v8' >/dev/null
"$cc" -std=c11 -O2 -Wall -Wextra -Werror -static -pthread -I"$2" \
    "$repo/src/joystick/xinput-probe.c" -o "$working/cha-xinput"
"$readelf" -h "$working/cha-xinput" | grep -E 'Machine:[[:space:]]*ARM' >/dev/null

install -Dm755 "$working/cha-xinput" "$out/usr/sbin/cha-xinput"
install -Dm644 "$module" "$out/.choko/xinput/raw_gadget.ko"
(
    cd "$out"
    sha256sum usr/sbin/cha-xinput .choko/xinput/raw_gadget.ko > SHA256SUMS
    sha256sum -c SHA256SUMS
)
printf 'Staged XInput runtime files in %s\n' "$out"
