#!/usr/bin/env bash
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
output=$(realpath -m -- "${1:?Usage: bash cores/cps3/build.sh OUTPUT.so [UPSTREAM.tar.gz]}")
revision=57f8015c2e0cdebcf42d3add2c314bb7448f9421
source_hash=0a8b245dac5dd1a01938127d0095a600d00770cca1ed467d75b9d965b1697d02
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
if [[ -e $output || -L $output ]]; then
    printf 'Output already exists: %s\n' "$output" >&2
    exit 1
fi
if [[ $# -ge 2 ]]; then
    cp -- "$2" "$work/source.tar.gz"
else
    curl --fail --location --silent --show-error --max-time 90 \
        "https://codeload.github.com/libretro/fbalpha2012_cps3/tar.gz/$revision" -o "$work/source.tar.gz"
fi
printf '%s  %s\n' "$source_hash" "$work/source.tar.gz" | sha256sum --check
tar -xzf "$work/source.tar.gz" -C "$work"

arm-linux-gnueabihf-gcc -O2 -fPIC -c "$here/compat.c" -o "$work/compat.o"
cd "$work/fbalpha2012_cps3-$revision/svn-current/trunk"
patch -p1 < "$here/save-nvram-on-unload.patch"
make -f makefile.libretro -j2 platform=classic_armv7_a7 \
    CC=arm-linux-gnueabihf-gcc CXX=arm-linux-gnueabihf-g++ GIT_VERSION='" unknown"' \
    LDFLAGS="-fPIC -static-libgcc -static-libstdc++ $work/compat.o"

core=fbalpha2012_cps3_libretro.so
required_glibc=$(arm-linux-gnueabihf-readelf --version-info "$core" |
    awk '{for (i=1;i<=NF;++i) if ($i ~ /^GLIBC_[0-9]+\.[0-9]+/) print substr($i,7)}' |
    sort -V | tail -n 1)
test -n "$required_glibc"
if [[ $(printf '%s\n' "$required_glibc" 2.28 | sort -V | tail -n 1) != 2.28 ]]; then
    printf 'Core requires glibc %s. The CHA has glibc 2.28.\n' "$required_glibc" >&2
    exit 1
fi
install -m 0755 -- "$core" "$output"
printf 'Required glibc: %s\n' "$required_glibc"
sha256sum "$output"
