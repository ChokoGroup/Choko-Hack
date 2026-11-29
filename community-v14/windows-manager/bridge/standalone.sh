#!/bin/sh
# Runs only in the recovery initramfs. Windows sees the RAM report, not eMMC.
case "${1:-}" in prereqs) exit 0 ;; esac
set -u
umask 077
B=/cha-manager/busybox
. /cha-manager/request
ROLE=/sys/bus/platform/devices/sunxi_usb_udc/otg_role
ROOT=/cha-internal
REPORT=/cha-report
IMAGE=/cha-manager/report.img
STATE=.choko/game-library/catalogue.tsv
VERSION=.choko/community-version
MAIN=opt/capcom/assets/games.txt
ROUTES=.choko/core-overrides/main.tsv
TITLE=.choko/main-carousel.name
CORE=.choko/patches
ROOT_MOUNTED=0

hold() { while :; do "$B" sleep 60; done; }
native_gadget() {
    for component in CONFIGFS.KO COMPOSE.KO USBHID.KO; do
        "$B" insmod "/cha-manager/$component" || return 1
    done
    "$B" mkdir -p /sys/kernel/config && "$B" mount -t configfs none /sys/kernel/config || return 1
    for path in /sys/devices/platform/soc/1c19000.usb/musb-hdrc.*.auto/mode; do
        [ -w "$path" ] || continue
        echo peripheral > "$path" || return 1
    done
    for attempt in 1 2 3 4 5; do
        set -- /sys/class/udc/*
        [ "$#" = 1 ] && [ -e "$1" ] && break
        "$B" sleep 1
    done
    [ "$#" = 1 ] && [ -e "$1" ] || return 1
    UDC=${1##*/}
    GADGET=/sys/kernel/config/usb_gadget/cha_manager_result
    "$B" mkdir "$GADGET" || return 1
    (
        set -e
        cd "$GADGET"
        echo 0x1d6b > idVendor
        echo 0x0104 > idProduct
        echo 0x0217 > bcdDevice
        "$B" mkdir -p strings/0x409 functions/hid.status configs/c.1
        echo 'CHA Manager save result' > strings/0x409/product
        echo 64 > functions/hid.status/report_length
        "$B" printf '\006\000\377\011\001\241\001\025\000\046\377\000\165\010\225\100\011\001\201\002\300' > functions/hid.status/report_desc
        "$B" ln -s "$GADGET/functions/hid.status" configs/c.1/hid.status
        echo "CHA-MGR-$TOKEN-READY" > strings/0x409/serialnumber
        echo "$UDC" > UDC
        echo '' > UDC
    )
}
publish() {
    if [ "$ROOT_MOUNTED" = 1 ]; then
        "$B" umount "$ROOT" || { echo 'Cannot unmount CHA library'; hold; }
        ROOT_MOUNTED=0
    fi
    if [ "$OPERATION" = save ]; then
        echo "$1 $2"
        echo "CHA-MGR-$TOKEN-$1" > "$GADGET/strings/0x409/serialnumber" || hold
        echo "$UDC" > "$GADGET/UDC" || hold
        if [ "${RETURN_TO_FEL:-0}" = 1 ] && [ -n "${MMC:-}" ] && bootstrap_ready; then
            "$B" sleep 12
            restart_to_fel "$GADGET/UDC"
        fi
        hold
    fi
    "$B" printf '%s\n%s\n%s\n' "$TOKEN" "$1" "$2" > "$REPORT/CHAINFO.TXT"
    "$B" sync
    "$B" umount "$REPORT" || { echo 'Cannot unmount report'; hold; }
    if [ -f /cha-manager/inbox.seed ] && [ "$1" = OK ] && [ "${BOOTSTRAP_READY:-0}" = 1 ]; then
        modprobe g_mass_storage file="$IMAGE,/cha-manager/inbox.img" luns=2 removable=1,1 ro=1,0 stall=0 \
            iProduct="CHA Manager Bootstrap" iSerialNumber="$TOKEN" || hold
        case "$(cat /sys/module/g_mass_storage/parameters/ro)" in Y,N|y,n|1,0) ;; *) hold ;; esac
        echo 2 > "$ROLE" || hold
        bootstrap_wait
    fi
    modprobe g_mass_storage file="$IMAGE" removable=1 ro=1 stall=0 \
        iProduct="CHA Manager Report" iSerialNumber="$TOKEN" || hold
    case "$(cat /sys/module/g_mass_storage/parameters/ro)" in Y|y|1) ;; *) hold ;; esac
    echo 2 > "$ROLE" || hold
    hold
}
fail() { echo "$*"; publish ERROR "$*"; }
regular() {
    candidate=$ROOT/$1
    [ -f "$candidate" ] && [ "$("$B" readlink -f "$candidate")" = "$candidate" ]
}
safe_dir() {
    candidate=$ROOT/$1
    [ -d "$candidate" ] && [ "$("$B" readlink -f "$candidate")" = "$candidate" ]
}
file_size() {
    "$B" ls -Ldn -- "$1" | "$B" awk '$1 ~ /^-/ && $5 ~ /^[0-9]+$/ {print $5; found=1} END {exit !found}'
}
copy_file() {
    if regular "$1" && [ "$(file_size "$ROOT/$1")" -le "$3" ]; then
        "$B" cp -- "$ROOT/$1" "$REPORT/$2" || fail "Cannot copy $1 into report"
    fi
}
hash_file() {
    if [ -e "$ROOT/$1" ] || [ -L "$ROOT/$1" ]; then
        regular "$1" || return 1
        hashed=$("$B" sha256sum "$ROOT/$1") || return 1
        echo "${hashed%% *}"
    else
        echo absent
    fi
}
. /cha-manager/core-maintenance.sh

bootstrap_ready() {
    disk_hash=$("$B" dd if="/dev/$MMC" bs=512 skip=16 count=2032 2>/dev/null | "$B" sha256sum)
    case "${disk_hash%% *}" in
        2db95d01d6a5b9e0da1b472eea07554f6bc9ae047a7b1a42286e8f3e000017a5|\
        093bcb59c1e2f2959dfcd6ecc5484db33a6986577a0266ff2dc772ba9e477e7d|\
        bdb443ed594c3ea3d8ded4612704c0cbd860b65304d1173cf77aee687d64a296) ;;
        *) return 1 ;;
    esac
    [ "$("$B" devmem 0x01f00104 32 2>/dev/null)" = 0x00000000 ]
}

bootstrap_wait() {
    while :; do
        "$B" sleep 1
        mailbox_restart_requested && bootstrap_ready || continue
        "$B" sleep 1
        restart_to_fel "$ROLE"
        hold
    done
}

restart_to_fel() {
    if "$B" devmem 0x01f00104 32 0xb0010fe1; then
        case "$("$B" devmem 0x01f00104 32 2>/dev/null)" in
            0xB0010FE1|0xb0010fe1)
                if [ "$1" = "$ROLE" ]; then echo 0 > "$1"; else echo '' > "$1"; fi
                "$B" sync
                "$B" reboot -f
                ;;
        esac
    fi
    "$B" devmem 0x01f00104 32 0
}

fingerprint() {
    echo "$CID"
    for input in "$VERSION" "$STATE" "$MAIN" "$ROUTES" "$TITLE"; do
        hash_file "$input" || return 1
    done
}

mount_for_write() {
    # s_state must be clean, and the ext4 recovery incompat bit must be clear.
    state=$("$B" dd if="$PART" bs=1 skip=1082 count=2 2>/dev/null | "$B" od -An -tu1)
    set -- $state
    [ "$#" = 2 ] && [ "$1" = 1 ] && [ "$2" = 0 ] || fail 'Shut down the CHA normally before editing'
    flags=$("$B" dd if="$PART" bs=1 skip=1120 count=1 2>/dev/null | "$B" od -An -tu1)
    set -- $flags
    [ "$#" = 1 ] && [ $(($1 & 4)) = 0 ] || fail 'The filesystem needs journal recovery'
    "$B" umount "$ROOT" || fail 'Cannot unmount read-only library'
    ROOT_MOUNTED=0
    "$B" mount -t ext4 -o rw,nosuid,nodev,noexec "$PART" "$ROOT" || fail 'Cannot open catalogue to save it'
    ROOT_MOUNTED=1
    fingerprint > /cha-manager/current && "$B" cmp -s /cha-manager/current /cha-manager/expected ||
        fail 'The catalogue changed after mounting'
}

"$B" mkdir -p "$ROOT" "$REPORT"
case "$OPERATION" in
    open)
        echo 0 > "$ROLE" || hold
        if [ -d /sys/module/g_mass_storage ]; then modprobe -r g_mass_storage || hold; fi
        [ -b /dev/loop0 ] || "$B" mknod /dev/loop0 b 7 0
        modprobe loop 2>/dev/null || :
        "$B" mount -t vfat -o loop,offset=1048576 "$IMAGE" "$REPORT" || { echo 'Cannot mount RAM report'; hold; }
        ;;
    save) native_gadget || { echo 'Cannot prepare save result over USB'; hold; } ;;
    *) hold ;;
esac

MMC=
for d in mmcblk0 mmcblk1 mmcblk2 mmcblk3; do
    sys=/sys/block/$d
    [ "$(cat "$sys/device/type" 2>/dev/null)" = MMC ] || continue
    [ -z "$MMC" ] || fail 'Multiple eMMC devices'
    MMC=$d
    CID=$(cat "$sys/device/cid") || fail 'Missing eMMC identity'
    [ "${#CID}" = 32 ] || fail 'Unexpected eMMC identity'
    case "$CID" in *[!0-9a-fA-F]*) fail 'Invalid eMMC identity' ;; esac
    [ "$(cat "$sys/size")" = 7405568 ] || fail 'Unexpected eMMC capacity'
    [ "$(cat "$sys/${d}p1/start")" = 2048 ] || fail 'Unexpected boot partition'
    [ "$(cat "$sys/${d}p2/start")" = 22528 ] || fail 'Unexpected Linux partition'
    case "$(cat "$sys/${d}p2/size")" in 7383040|1048576) ;; *) fail 'Unexpected Linux partition size' ;; esac
done
[ -n "$MMC" ] || fail 'No supported internal eMMC'
PART=/dev/${MMC}p2
"$B" mount -t ext4 -o ro,noload,nosuid,nodev,noexec "$PART" "$ROOT" || fail 'Cannot open internal storage read-only'
ROOT_MOUNTED=1
regular "$VERSION" || fail 'Choko Community Update is required'
case "$(cat "$ROOT/$VERSION")" in 14.0.0|14.1.0|14.1.1|14.1.2) ;; *) fail 'Unsupported Choko version' ;; esac
regular opt/capcom/choko-game-library.lib.sh || fail 'The shared internal library is missing'
for marker in cha_library_transaction cha_library_view cha_library_import; do
    "$B" grep -Fq "$marker()" "$ROOT/opt/capcom/choko-game-library.lib.sh" || fail 'Unsupported internal library'
done
fingerprint > /cha-manager/current || fail 'Cannot fingerprint catalogue'

if [ "$OPERATION" = open ]; then
    if [ -f /cha-manager/inbox.seed ]; then
        . /cha-manager/mailbox.sh
        if bootstrap_ready && mailbox_create; then
            BOOTSTRAP_READY=1
            echo yes > "$REPORT/FELREADY.TXT"
        fi
    fi
    "$B" cp /cha-manager/current "$REPORT/DEVICE.TXT" || fail 'Cannot copy device fingerprint'
    copy_file "$VERSION" VERSION.TXT 32
    copy_file "$STATE" STATE.TSV 2097152
    copy_file "$MAIN" MAIN.TXT 131072
    copy_file "$ROUTES" CORES.TSV 131072
    copy_file "$TITLE" TITLE.TXT 1024
    for pair in fs/configfs/configfs.ko:CONFIGFS.KO \
        drivers/usb/gadget/libcomposite.ko:COMPOSE.KO drivers/usb/gadget/function/usb_f_hid.ko:USBHID.KO; do
        copy_file "usr/lib/modules/5.0.0/kernel/${pair%:*}" "${pair#*:}" 524288
    done
    "$B" mkdir -p /cha-boot
    if "$B" mount -t vfat -o ro,nosuid,nodev,noexec "/dev/${MMC}p1" /cha-boot; then
        for pair in zImage:NATIVE.ZIM sun8i-h3-orangepi-pc.dtb:NATIVE.DTB; do
            bootfile="/cha-boot/${pair%:*}"
            if [ -f "$bootfile" ] && [ "$(file_size "$bootfile")" -le 5242880 ]; then
                "$B" cp "$bootfile" "$REPORT/${pair#*:}" || fail 'Cannot copy native recovery assets'
            fi
        done
        "$B" umount /cha-boot || fail 'Cannot close the boot partition'
    fi
    : > "$REPORT/INSTALLED.TXT"
    if safe_dir "$CORE"; then
        for f in "$ROOT/$CORE/"*.so; do
            regular "$CORE/${f##*/}" || continue
            [ "${f##*/}" != router.so ] || continue
            # The names are NUL-terminated in ELF. Split those strings for the ARM BusyBox applets.
            "$B" tr '\000' '\n' < "$f" | "$B" awk '
                $0=="retro_load_game" {load=1} $0=="retro_api_version" {api=1}
                load && api {exit} END {exit !(load && api)}' || continue
            echo "${f##*/}" >> "$REPORT/INSTALLED.TXT"
        done
    fi
    core_cleanup_report || fail 'Cannot build the core dependency report'
    "$B" mkdir "$REPORT/PREVIEW" "$REPORT/SOUND" || fail 'Cannot create preview folders'
    : > "$REPORT/MEDIA.TSV"
    : > "$REPORT/DEPEND.TSV"
    : > /cha-manager/rows
    [ ! -f "$REPORT/MAIN.TXT" ] || "$B" awk 'NF>=9 && $1 !~ /^#/ {print "stock\t"$6"\t"$5"\t"$7}' "$REPORT/MAIN.TXT" >> /cha-manager/rows
    if [ -f "$REPORT/STATE.TSV" ]; then
        "$B" awk -F '\t' 'BEGIN {OFS=FS}
            $1=="G" {art[$2]=$6; music[$2]=$7} $1=="T" {alternate[$2]=$3}
            $1=="E" {split($6, f, /[ \t]+/); games[$3 FS $4 FS f[5] FS f[7]]=$3}
            END {for (item in games) {id=games[item]; print item,(art[id]?art[id]:"-"),
                (music[id]?music[id]:"-"),(alternate[id]?alternate[id]:"-")}}' "$REPORT/STATE.TSV" >> /cha-manager/rows
    fi
    "$B" sort -u /cha-manager/rows > /cha-manager/distinct
    "$B" mkdir -p /cha-manager/cache
    preview_left=45000000 sound_left=60000000
    media_file() {
        kind=$1 location=$2
        regular "$location" || return 0
        length=$(file_size "$ROOT/$location") || return 0
        [ "$length" -gt 0 ] || return 0
        case "$location" in
            .choko/game-library/media/*)
                digest=${location##*/}
                case "$digest" in *[!a-f0-9]*|'') return 0 ;; esac
                [ "${#digest}" = 64 ] || return 0
                ;;
            *)
                cached=$("$B" printf '%s' "$location" | "$B" sha256sum)
                cached=/cha-manager/cache/${cached%% *}
                if [ ! -f "$cached" ]; then hash_file "$location" > "$cached" || return 0; fi
                digest=$("$B" cat "$cached") || return 0
                ;;
        esac
        if [ "$base" = yes ]; then
            "$B" printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$ref" "$key" "$kind" "$digest" "$length" "$location" >> "$REPORT/DEPEND.TSV"
        fi
        case "$kind" in
            art) directory=PREVIEW; extension=png; remaining=$preview_left ;;
            music|alternate) directory=SOUND; extension=ogg; remaining=$sound_left ;;
            *) return 0 ;;
        esac
        name=$digest.$extension
        if [ ! -f "$REPORT/$directory/$name" ]; then
            if [ "$length" -gt 16777216 ] || [ "$length" -gt "$remaining" ]; then
                "$B" printf '%s\t%s\t%s\t-\n' "$ref" "$key" "$kind" >> "$REPORT/MEDIA.TSV"
                return 0
            fi
            "$B" cp "$ROOT/$location" "$REPORT/$directory/$name" || fail 'Cannot copy preview'
            case "$kind" in art) preview_left=$((preview_left - length));; *) sound_left=$((sound_left - length));; esac
        fi
        "$B" printf '%s\t%s\t%s\t%s/%s\n' "$ref" "$key" "$kind" "$directory" "$name" >> "$REPORT/MEDIA.TSV"
    }
    tab=$("$B" printf '\t')
    while IFS="$tab" read -r ref key card track art_hash track_hash alt_hash; do
        case "$key" in *[!a-zA-Z0-9_.-]*|.*|'') continue ;; esac
        case "$card" in *[!a-zA-Z0-9_.+-]*|.*) card=generic.png ;; esac
        case "$track" in *[!a-zA-Z0-9_.+-]*|.*) track=silent.ogg ;; esac
        base=no assets=opt/capcom/assets romdir=usr/share/roms
        case "$ref" in
            stock) base=yes ;;
            legacy:*) base=yes; assets=.choko/assets; romdir=usr/share/roms/${ref#legacy:} ;;
        esac
        art="$assets/games/$card"
        primary="$assets/sounds/$track"
        alternate="$assets/sounds/music/set2/$track"
        if [ "$base" = yes ]; then
            archive=$key
            case "$key" in md_* ) case "$key" in *.zip) ;; *) archive=${key#md_}.zip ;; esac ;; esac
            regular "$romdir/$key" && archive=$key
            media_file rom "$romdir/$archive"
            if [ "$ref" != stock ]; then media_file bios "$romdir/neogeo.zip"; fi
            media_file controls "$assets/options/${key%.zip}.png"
            media_file large "$assets/options/large/${key%.zip}.png"
        else
            art= primary= alternate=
            [ "${#art_hash}" != 64 ] || art=".choko/game-library/media/$art_hash"
            [ "${#track_hash}" != 64 ] || primary=".choko/game-library/media/$track_hash"
            [ "${#alt_hash}" != 64 ] || alternate=".choko/game-library/media/$alt_hash"
        fi
        if [ "$base" = yes ]; then
            regular "$art" || art="opt/capcom/assets/games/$card"
            regular "$art" || art=opt/capcom/assets/games/generic.png
            regular "$primary" || primary="opt/capcom/assets/sounds/$track"
            regular "$alternate" || alternate="opt/capcom/assets/sounds/music/set2/$track"
        fi
        media_file art "$art"
        media_file music "$primary"
        media_file alternate "$alternate"
    done < /cha-manager/distinct
    "$B" rm -rf /cha-manager/cache
    publish OK 'Internal lists opened read-only'
fi

[ "$OPERATION" = save ] || fail 'Unknown request'
"$B" cmp -s /cha-manager/current /cha-manager/expected || fail 'The device or catalogue changed. Open it again.'
actual=$("$B" sha256sum /cha-manager/update) || fail 'Missing edit payload'
[ "${actual%% *}" = "$PAYLOAD_HASH" ] || fail 'Edit payload did not verify'
if [ "${CORE_REMOVE:-0}" = 1 ]; then core_cleanup_save; fi
if [ "${CORE_RENAME:-0}" = 1 ]; then core_rename_save; fi

asset_source() {
    if [ "$1" = - ]; then
        input=/cha-manager/blob/$2
    else
        case "$1" in usr/share/roms/*|opt/capcom/assets/*|.choko/assets/*) ;; *) return 1 ;; esac
        regular "$1" || return 1
        input=$ROOT/$1
    fi
    [ -f "$input" ] && [ "$(file_size "$input")" = "$3" ] || return 1
    actual=$("$B" sha256sum "$input") || return 1
    [ "${actual%% *}" = "$2" ]
}

reserve=8192
tab=$("$B" printf '\t')
while IFS="$tab" read -r store digest length original; do
    case "$store" in media|roms) ;; *) fail 'Invalid asset destination' ;; esac
    case "$digest" in *[!a-f0-9]*|'') fail 'Invalid asset checksum' ;; esac
    [ "${#digest}" = 64 ] || fail 'Invalid asset checksum'
    case "$length" in *[!0-9]*|'') fail 'Invalid asset size' ;; esac
    [ "$length" -gt 0 ] && [ "$length" -le 1073741824 ] || fail 'Unsupported asset size'
    path="$ROOT/.choko/game-library/$store/$digest"
    if [ -e "$path" ] || [ -L "$path" ]; then
        [ "$(hash_file ".choko/game-library/$store/$digest")" = "$digest" ] || fail 'Existing shared file differs'
    else
        asset_source "$original" "$digest" "$length" || fail 'An asset changed or did not pass verification'
        reserve=$((reserve + (length + 1023) / 1024))
    fi
done < /cha-manager/assets
free=$("$B" df -Pk "$ROOT" | "$B" awk 'NR==2 {print $4}')
[ "${free:-0}" -ge "$reserve" ] || fail 'Insufficient free internal storage'
mount_for_write
safe_dir .choko || fail 'Unexpected Choko directory'
for rel in .choko/game-library .choko/game-library/backups .choko/game-library/roms .choko/game-library/media; do
    path="$ROOT/$rel"
    [ ! -L "$path" ] || fail 'Unexpected symbolic link in library'
    [ -d "$path" ] || "$B" mkdir -m 700 "$path" || fail 'Cannot create backup directory'
    safe_dir "$rel" || fail 'Unexpected library directory'
done
backup="$ROOT/.choko/game-library/backups/windows-$TOKEN"
"$B" mkdir -m 700 "$backup" || fail 'Cannot create catalogue backup'
if regular "$STATE"; then
    "$B" cp "$ROOT/$STATE" "$backup/catalogue.tsv" && "$B" cmp -s "$ROOT/$STATE" "$backup/catalogue.tsv" ||
        fail 'Cannot verify the catalogue backup'
else
    : > "$backup/catalogue.was-absent" || fail 'Cannot record absence of catalogue'
fi
: > /cha-manager/created
asset_failure() {
    while IFS= read -r path; do "$B" rm -f "$path"; done < /cha-manager/created
    fail "$1"
}
while IFS="$tab" read -r store digest length original; do
    path="$ROOT/.choko/game-library/$store/$digest"
    [ ! -e "$path" ] || continue
    asset_source "$original" "$digest" "$length" || asset_failure 'Cannot recheck source asset'
    blob=$("$B" mktemp "$ROOT/.choko/game-library/$store/.windows-XXXXXX") || asset_failure 'Cannot stage asset'
    if ! "$B" cp "$input" "$blob" || ! "$B" cmp -s "$input" "$blob" || ! "$B" mv "$blob" "$path"; then
        "$B" rm -f "$blob"
        asset_failure 'Cannot install a verified asset'
    fi
    echo "$path" >> /cha-manager/created
done < /cha-manager/assets
staged=$("$B" mktemp "$ROOT/.choko/game-library/.windows-XXXXXX") || asset_failure 'Cannot stage catalogue'
if ! "$B" cp /cha-manager/update "$staged" || ! "$B" cmp -s /cha-manager/update "$staged"; then
    "$B" rm -f "$staged"; asset_failure 'Cannot verify staged catalogue'
fi
"$B" sync
"$B" mv -f "$staged" "$ROOT/$STATE" || { "$B" rm -f "$staged"; asset_failure 'Cannot activate staged catalogue'; }
"$B" sync
"$B" umount "$ROOT" || fail 'Save could not be unmounted'
ROOT_MOUNTED=0
"$B" mount -t ext4 -o ro,noload "$PART" "$ROOT" || fail 'Save could not be reopened for readback'
ROOT_MOUNTED=1
"$B" cmp -s /cha-manager/update "$ROOT/$STATE" || fail 'Catalogue readback differs'
publish OK ".choko/game-library/backups/windows-$TOKEN"
