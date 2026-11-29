#!/bin/bash
# Build in a temporary Debian armhf toolchain rooted in RAM.
set -euo pipefail
export LC_ALL=C

output=${1:?Usage: build-on-cha.sh OUTPUT.so}
root=${CHA_ROOT:-}
busybox="$root/bin/busybox"
downloader="$root/.choko/busybox"
builder=$(cd -- "$(dirname -- "$0")" && pwd)
manifest=$builder/debian-armhf.tsv
save_patch=$builder/save-nvram-on-unload.patch
revision=57f8015c2e0cdebcf42d3add2c314bb7448f9421
source_hash=0a8b245dac5dd1a01938127d0095a600d00770cca1ed467d75b9d965b1697d02
source "$builder/../core-builder.lib.sh"

[[ ! -e $output && ! -L $output && -s $manifest && -s $save_patch ]] || exit 1
scratch=$(mktemp -d "$root/run/cha-cps3-build.XXXXXX")
mounted=no
cleanup() {
    if [[ $mounted == yes ]]; then umount "$scratch" || return; fi
    rmdir "$scratch"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mount -t tmpfs -o size=208m,nosuid,exec tmpfs "$scratch"
mounted=yes
mkdir "$scratch"/{toolchain,source}
toolchain="$scratch/toolchain"
package="$scratch/package.deb"
core_archive="$scratch/cps3.tar.gz"

printf '  Fetching and verifying CPS-3 source from Libretro...\n' >&2
cha_builder_fetch "https://codeload.github.com/libretro/fbalpha2012_cps3/tar.gz/$revision" \
    "$source_hash" 1129854 "$core_archive" || { echo '  CPS-3 source download or checksum failed.' >&2; exit 1; }
printf '  Fetching the ARM toolchain from Debian...\n' >&2
cha_builder_toolchain "$manifest" "$toolchain" "$package"

"$busybox" gzip -dc "$core_archive" | "$busybox" tar -xf - -C "$scratch/source"
rm -f -- "$core_archive"
mv -- "$scratch/source/fbalpha2012_cps3-$revision" "$toolchain/work"
(
    cd "$toolchain/work/svn-current/trunk"
    "$busybox" patch -p1 < "$save_patch"
) >&2
# The CHA's clock can start at 1970. Give the make inputs local timestamps.
find "$toolchain/work" -type f -exec touch {} +

printf '  Compiling the CPS-3 core on this CHA...\n' >&2
log="$scratch/make.log"
if ! chroot "$toolchain" /usr/bin/env -i PATH=/usr/bin:/bin LC_ALL=C TMPDIR=/tmp /bin/bash -ec '
    cd /work/svn-current/trunk
    exec make -f makefile.libretro -j1 platform=classic_armv7_a7 CC=gcc-8 CXX=g++-8 \
        GIT_VERSION="\" unknown\"" LDFLAGS="-fPIC -static-libgcc -static-libstdc++"
' > "$log" 2>&1; then
    tail -12 "$log" >&2
    exit 1
fi
install -m 0644 -- "$toolchain/work/svn-current/trunk/fbalpha2012_cps3_libretro.so" "$output"
