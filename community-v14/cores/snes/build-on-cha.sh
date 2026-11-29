#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
export LC_ALL=C

result=${1:?Usage: build-on-cha.sh OUTPUT_DIRECTORY}
root=${CHA_ROOT:-}
builder=$(cd -- "$(dirname -- "$0")" && pwd)
busybox="$root/bin/busybox"
downloader="$root/.choko/busybox"
manifest="$builder/../cps3-builder/debian-armhf.tsv"
revision=a79dfe9047e7fec58808aefe48ad2bf499c7af11
source_hash=ed988a94a83ac67c2f8afa89dd7d444e61dc2f47ab9e4c75d8c90a46ce779975
source "$builder/../core-builder.lib.sh"

[[ -d $result && ! -L $result && ! -e $result/snes9x2005-cha.so ]] || exit 1
scratch=$(mktemp -d "$root/run/cha-snes-build.XXXXXX")
mounted=no
cleanup() {
    if [[ $mounted == yes ]]; then umount "$scratch" || return; fi
    rmdir "$scratch"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mount -t tmpfs -o size=208m,nosuid,exec tmpfs "$scratch"
mounted=yes
toolchain=$scratch/toolchain
mkdir "$toolchain"

printf '  Downloading and verifying the pinned Snes9x source...\n' >&2
cha_builder_fetch "https://codeload.github.com/libretro/snes9x2005/tar.gz/$revision" \
    "$source_hash" 318427 "$scratch/source.tar.gz" ||
    { echo '  Snes9x download or SHA256 verification failed.' >&2; exit 1; }
printf '  Preparing the pinned Debian ARM compiler and glibc...\n' >&2
cha_builder_toolchain "$manifest" "$toolchain" "$scratch/package.deb"
"$busybox" gzip -dc "$scratch/source.tar.gz" | "$busybox" tar -xf - -C "$toolchain"
mv "$toolchain/snes9x2005-$revision" "$toolchain/work"
rm "$scratch/source.tar.gz"
src=$toolchain/work

printf '  Applying the fixed video, audio and ABI adapter...\n' >&2
awk '
    $0=="#define AUDIO_SAMPLE_RATE       32040" {sub(/32040/, "44100"); audio++}
    $0=="void retro_run(void)" {print "#include \"cha_video.h\"\n"; entry++}
    index($0,"video_cb(GFX.Screen, IPPU.RenderedScreenWidth, IPPU.RenderedScreenHeight, GFX.Pitch);") {
        sub(/video_cb\(/,"cha_video_refresh("); normal++
    }
    index($0,"video_cb(NULL, IPPU.RenderedScreenWidth, IPPU.RenderedScreenHeight, GFX.Pitch);") {
        sub(/video_cb\(/,"cha_video_refresh("); duplicate++
    }
    {print}
    END {exit !(audio==1 && entry==1 && normal==1 && duplicate==2)}
' "$src/libretro.c" > "$src/libretro.cha.c"
mv "$src/libretro.cha.c" "$src/libretro.c"
cp "$builder/src/cha_video.h" "$builder/src/cha_stat.c" "$src/"
find "$src" -type f -exec touch {} +

printf '  Compiling Snes9x 2005 on this CHA (one compiler job)...\n' >&2
run_arm() {
    chroot "$toolchain" /usr/bin/env -i PATH=/usr/bin:/bin LC_ALL=C TMPDIR=/tmp "$@"
}
if ! run_arm /bin/bash -ec '
    cd /work
    export CFLAGS="-std=gnu99 -D_TIME_BITS=32 -mcpu=cortex-a7 -mfpu=neon-vfpv4 -mfloat-abi=hard"
    make -j1 platform=unix LOAD_FROM_MEMORY=0 CC=gcc-8 GIT_VERSION=
    gcc-8 -fPIC -O2 -D__NO_INLINE__ $CFLAGS -c cha_stat.c -o cha_stat.o
    shopt -s globstar nullglob
    set -- source/*.o libretro.o libretro-common/**/*.o cha_stat.o
    gcc-8 -shared -fPIC -Wl,--no-undefined -Wl,--version-script=link.T \
        -o snes9x2005-cha.so "$@" -Wl,--no-as-needed -l:libm.so.6 -l:libc.so.6
' > "$result/COMPILE.log" 2>&1; then
    tail -15 "$result/COMPILE.log" >&2
    exit 1
fi

printf '  Checking the ARM hard-float library and glibc requirements...\n' >&2
core=$src/snes9x2005-cha.so
run_arm /usr/bin/arm-linux-gnueabihf-readelf -h -d -V --dyn-syms --wide /work/snes9x2005-cha.so > "$result/ELF.txt"
report=$result/ELF.txt
grep -Eq 'Class:.*ELF32' "$report" &&
    grep -Eq 'Data:.*little endian' "$report" &&
    grep -Eq 'Type:.*DYN' "$report" &&
    grep -Eq 'Machine:.*ARM' "$report" &&
    grep -Fq 'hard-float ABI' "$report" &&
    grep -Eq 'GLOBAL.*DEFAULT.*[0-9] +retro_load_game' "$report" &&
    grep -Eq 'GLOBAL.*DEFAULT.*[0-9] +retro_api_version' "$report" &&
    awk '
        /GLIBC_PRIVATE|\(RPATH\)|\(RUNPATH\)/ {bad=1}
        /\(NEEDED\)/ && $0 !~ /\[(libc[.]so[.]6|libm[.]so[.]6|libgcc_s[.]so[.]1|ld-linux-armhf[.]so[.]3)\]/ {bad=1}
        {
            line=$0
            while (match(line,/GLIBC_[0-9]+[.][0-9]+([.][0-9]+)?/)) {
                split(substr(line,RSTART+6,RLENGTH-6),v,".")
                if (v[1]>2 || (v[1]==2 && (v[2]>28 || (v[2]==28 && v[3]>0)))) bad=1
                seen=1; line=substr(line,RSTART+RLENGTH)
            }
        }
        END {exit (bad || !seen)}
    ' "$report" || { echo '  Core failed its ARM, libretro or glibc ABI checks.' >&2; exit 1; }

{
    printf 'Upstream: https://github.com/libretro/snes9x2005\nRevision: %s\nSource SHA256: %s\n' "$revision" "$source_hash"
    printf 'Target: Cortex-A7, ARM hard-float, glibc 2.28 or earlier\nAudio: 44100 Hz\nVideo: packed RGB565 256x224\n'
    run_arm /usr/bin/gcc-8 --version
    printf 'Output SHA256: '; sha256sum "$core" | cut -d ' ' -f1
} > "$result/BUILD-MANIFEST.txt"
cp "$src/copyright" "$result/UPSTREAM-COPYRIGHT.txt"
cp "$builder/LICENSE" "$result/ADAPTER-LICENSE.txt"
cp "$builder/LICENSING.md" "$result/LICENSING.md"
cp "$manifest" "$result/DEBIAN-INPUTS.tsv"
cp "$toolchain/usr/share/doc/libc6/copyright" "$result/DEBIAN-GLIBC-COPYRIGHT.txt"
install -m 0644 "$core" "$result/snes9x2005-cha.so"
