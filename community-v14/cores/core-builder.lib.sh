# Common download and Debian armhf toolchain preparation for the CHA.
cha_builder_fetch() (
    local url=$1 hash=$2 bytes=$3 destination=$4
    ulimit -f "$(((bytes + 1023) / 1024))" || exit 1
    "$downloader" timeout 90 "$downloader" wget -q -O "$destination" "$url" &&
        [[ $(wc -c < "$destination") -eq $bytes ]] &&
        printf '%s  %s\n' "$hash" "$destination" | sha256sum -c - >/dev/null
)

cha_builder_toolchain() {
    local manifest=$1 toolchain=$2 package=$3 hash bytes path
    while IFS=$'\t' read -r hash bytes path; do
        [[ $hash =~ ^[a-f0-9]{64}$ && $bytes =~ ^[0-9]+$ && $path == pool/main/*.deb ]] || return 1
        printf '  Preparing %s...\n' "${path##*/}" >&2
        if ! cha_builder_fetch "https://archive.debian.org/debian/$path" "$hash" "$bytes" "$package" ||
           ! "$busybox" ar -p "$package" data.tar.xz | "$busybox" xz -dc | "$busybox" tar -xf - -C "$toolchain"; then
            printf '  Failed to download, verify or extract %s.\n' "${path##*/}" >&2
            return 1
        fi
        rm -f -- "$package" || return 1
    done < "$manifest"
    mkdir -p -- "$toolchain/dev" "$toolchain/tmp" &&
        ln -s bash "$toolchain/bin/sh" &&
        mknod -m 666 "$toolchain/dev/null" c 1 3
}
