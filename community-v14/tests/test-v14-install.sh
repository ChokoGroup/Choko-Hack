#!/bin/sh
# Arguments are the RC ZIP, base CHA executable, factory kernel and official payload.
set -eu
repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
mkdir "$fixture/boot" "$fixture/upgrade" "$fixture/first" "$fixture/failed" "$fixture/wrong-loader" "$fixture/fel-fail" "$fixture/sd"
cp "$3" "$fixture/boot/zImage"
python3 -m zipfile -e "$1" "$fixture/pack"
first="$fixture/pack/FILES_TO_COPY_TO_CHA_DRIVE"
up="$fixture/pack/CHA_MOD"
archive="$up/hackinstall.tar.xz"
cmp "$archive" "$first/hackinstall.tar.xz"
PAYLOAD_SHA256=$(sed -n 's/^PAYLOAD_SHA256=//p' "$up/usb_exec.sh")
CHA_RELEASE=$(sed -n 's/^CHA_RELEASE=//p' "$up/usb_exec.sh")
. "$repo/installer/apply.sh"
. "$repo/installer/refresh.sh"

# The bootloader byte operations are exercised separately with saved prefixes.
fel_preflight() {
    [ "${root##*/}" != wrong-loader ]
}
fel_enable() {
    [ "${root##*/}" != fel-fail ] &&
        grep -q '^export CHOKOVERSION="13.3.0"$' "$root/etc/init.d/S20usbcheck" &&
        touch "$1/fel-verified"
}
fel_undo() {
    rm -f "$1/fel-verified"
}
cha_boot_matches_root() {
    [ "${root##*/}" = sd ] && [ "$boot" = "$fixture/boot" ] || return 1
    cha_media=SD
}

for kind in first upgrade failed wrong-loader fel-fail sd; do
    target="$fixture/$kind"
    mkdir -p "$target/opt/capcom/assets/retro" "$target/usr/share/roms"
    cp "$2" "$target/opt/capcom/capcom"
    printf 'owner list\n' > "$target/opt/capcom/assets/games.txt"
    printf 'stock badge\n' > "$target/opt/capcom/assets/CP2.png"
    printf 'stock bezel\n' > "$target/opt/capcom/assets/retro/bezel1l.png"
    printf 'owner game\n' > "$target/usr/share/roms/sentinel.zip"
done

run_install first "$fixture/first" "$fixture/boot" "$archive"
test -d "$fixture/first/boot"
test "$CHA_RELEASE" = 14.1.3
test "$(cat "$fixture/first/.choko/community-version")" = "$CHA_RELEASE"
test -x "$fixture/first/usr/bin/bash"
test -x "$fixture/first/usr/sbin/cha-xinput"
test -e "$fixture/first/.choko/runafterupdate"
test -f "$fixture/first/opt/capcom/choko-game-cores.lib.sh"
test -f "$fixture/first/opt/capcom/choko-core-library.lib.sh"
test -x "$fixture/first/opt/capcom/cha-list-mount"
test -x "$fixture/first/opt/capcom/cha-kms-handoff.so"
test -x "$fixture/first/opt/capcom/choko-list-switch.sh"
test -s "$fixture/first/opt/capcom/cha-list-icon.png"
test -s "$fixture/first/opt/capcom/cha-list-icon-over.png"
test -s "$fixture/first/opt/capcom/cha-list-icon-gold.png"
test -s "$fixture/first/opt/capcom/cha-list-icon-gold-over.png"
for style in ribbed classic modern; do
    test -s "$fixture/first/opt/capcom/cha-portrait/$style.png"
done
cps3_builder=opt/capcom/cps3-builder
test -x "$fixture/first/$cps3_builder/build-on-cha.sh"
test -s "$fixture/first/$cps3_builder/debian-armhf.tsv"
test -s "$fixture/first/$cps3_builder/save-nvram-on-unload.patch"
test ! -e "$fixture/first/opt/capcom/core-router/cps3.so"
grep -Fxq "export CHOKOVERSION=\"$CHA_RELEASE\"" "$fixture/first/etc/init.d/S20usbcheck"
test "$(tail -1 "$fixture/first/.cha-v14-backup/inventory" | cut -d'|' -f1)" = etc/init.d/S20usbcheck

for kind in upgrade failed wrong-loader fel-fail sd; do
    target="$fixture/$kind"
    tar -xf "$4" -C "$target"
    rm "$target/.choko/runafterupdate"
    init="$target/etc/init.d/S20usbcheck"
    sed -i '0,/_var_wait_for_USB_countdown=7/s//_var_wait_for_USB_countdown=12/' "$init"
    cp "$init" "$target/prior-startup"
done

run_install upgrade "$fixture/sd" "$fixture/boot" "$archive" SD
test ! -e "$fixture/sd/.cha-v14-backup/fel-verified"
test -r "$fixture/sd/opt/capcom/choko-boot-media.sh"
test "$(cat "$fixture/sd/opt/capcom/assets/games.txt")" = 'owner list'
run_install undo "$fixture/sd" "$fixture/boot" "$archive" SD
cmp "$fixture/sd/prior-startup" "$fixture/sd/etc/init.d/S20usbcheck"
if run_install upgrade "$fixture/wrong-loader" "$fixture/boot" "$archive" SD; then exit 1; fi
test ! -e "$fixture/wrong-loader/.cha-v14-backup"

run_install upgrade "$fixture/upgrade" "$fixture/boot" "$archive"
test -f "$fixture/upgrade/.cha-v14-backup/fel-verified"
grep -qx 'input_delay 12' "$fixture/upgrade/.choko/boot-settings.conf"
test ! -e "$fixture/upgrade/.choko/runafterupdate"
cmp "$fixture/first/usr/sbin/cha-xinput" "$fixture/upgrade/usr/sbin/cha-xinput"
cmp "$fixture/first/etc/init.d/S20usbcheck" "$fixture/upgrade/etc/init.d/S20usbcheck"

# Older v14 packages did not track badge PNGs. Preserve a badge the owner
# added themselves, and record newly installed badges as removable by Undo.
badge_dir=opt/capcom/cha-metadata/systems
for image in "$fixture/first/$badge_dir/"*.png; do
    cmp "$image" "$fixture/upgrade/$badge_dir/${image##*/}"
    rm "$fixture/upgrade/$badge_dir/${image##*/}"
done
set -- "$fixture/first/$badge_dir/"*.png
test "$#" -eq 12
test -f "$fixture/first/$badge_dir/arcade-classic.png"
test -f "$fixture/first/$badge_dir/console-classic.png"
printf 'owner Mega Drive badge\n' > "$fixture/original-megadrive"
cp "$fixture/original-megadrive" "$fixture/upgrade/$badge_dir/megadrive.png"
inventory="$fixture/upgrade/.cha-v14-backup/inventory"
printf '14.1.2\n' > "$fixture/upgrade/.choko/community-version"
previous_version=$(digest "$fixture/upgrade/.choko/community-version")
awk -F '|' -v p="$badge_dir/" 'index($1,p)!=1' "$inventory" > "$fixture/older-inventory"
cp "$fixture/older-inventory" "$inventory"

# The manager library was absent from the original v14 installs.
manager=opt/capcom/choko-game-cores.lib.sh
core_library=opt/capcom/choko-core-library.lib.sh
control_index=opt/capcom/cha-control-diagrams.txt
router=opt/capcom/core-router/router.so
poweroff=etc/init.d/S11chokopoweroff
rm "$fixture/upgrade/$manager" "$fixture/upgrade/$core_library"
rm "$fixture/upgrade/$control_index"
rm "$fixture/upgrade/$cps3_builder/build-on-cha.sh" "$fixture/upgrade/$cps3_builder/debian-armhf.tsv"
rm "$fixture/upgrade/$cps3_builder/save-nvram-on-unload.patch"
awk -F '|' -v p="$manager" -v q="$core_library" -v r="$cps3_builder/" -v c="$control_index" \
    '$1!=p && $1!=q && $1!=c && index($1,r)!=1' "$inventory" > "$fixture/older-inventory"
cp "$fixture/older-inventory" "$inventory"

# An existing v14 install can still have the renderer that uses factory artwork
# and none of the new panels.
portrait=opt/capcom/portrait.so
portrait_art=opt/capcom/cha-portrait
rm "$fixture/upgrade/opt/capcom/cha-list-icon-gold.png" "$fixture/upgrade/opt/capcom/cha-list-icon-gold-over.png"
rm "$fixture/upgrade/$portrait_art/"*.png
printf 'Earlier v14 portrait renderer\n' > "$fixture/upgrade/$portrait"
previous_portrait=$(digest "$fixture/upgrade/$portrait")
awk -F '|' -v p="$portrait" -v h="$previous_portrait" -v a="$portrait_art/" \
    'BEGIN {OFS="|"} index($1,a)==1 || $1 ~ /^opt\/capcom\/cha-list-icon-gold(-over)?\.png$/ {next}
     $1==p {$3=h} {print}' \
    "$inventory" > "$fixture/older-inventory"
cp "$fixture/older-inventory" "$inventory"

# Simulate an earlier menu file and a tracked, later user edit.
menu=opt/capcom/choko-ui.lib.sh
inventory="$fixture/upgrade/.cha-v14-backup/inventory"
printf '\n# Earlier v14 menu\n' >> "$fixture/upgrade/$menu"
printf '\nEarlier v14 router\n' >> "$fixture/upgrade/$router"
printf '\n# Earlier v14 shutdown script\n' >> "$fixture/upgrade/$poweroff"
previous=$(digest "$fixture/upgrade/$menu")
previous_router=$(digest "$fixture/upgrade/$router")
previous_poweroff=$(digest "$fixture/upgrade/$poweroff")
awk -F '|' -v p="$menu" -v h="$previous" -v r="$router" -v s="$previous_router" -v d="$poweroff" -v v="$previous_poweroff" -v cv="$previous_version" \
    'BEGIN {OFS="|"} $1==p {$3=h} $1==r {$3=s} $1==d {$3=v} $1==".choko/community-version" {$3=cv} {print}' \
    "$inventory" > "$fixture/older-inventory"
cp "$fixture/older-inventory" "$inventory"
cp "$fixture/upgrade/$menu" "$fixture/older-menu"

maintenance_files='etc/init.d/S20usbcheck etc/init.d/S20joystick .choko/S20joystick.choko .choko/xinput/raw_gadget.ko usr/sbin/cha-xinput opt/capcom/cha-metadata/badges.so'
for path in $maintenance_files; do
    printf '%s\n' 'Earlier v14 installed file' > "$fixture/upgrade/$path"
    previous_digest=$(digest "$fixture/upgrade/$path")
    awk -F '|' -v p="$path" -v h="$previous_digest" 'BEGIN {OFS="|"} $1==p {$3=h} {print}' \
        "$inventory" > "$fixture/older-inventory"
    cp "$fixture/older-inventory" "$inventory"
done
printf '\n# User edit\n' >> "$fixture/upgrade/$menu"
if run_refresh "$fixture/upgrade" "$archive"; then
    echo 'Refresh accepted an unknown edit.' >&2
    exit 1
fi
cmp "$inventory" "$fixture/older-inventory"
cp "$fixture/older-menu" "$fixture/upgrade/$menu"
run_refresh "$fixture/upgrade" "$archive"
run_refresh "$fixture/upgrade" "$archive"
test "$(cat "$fixture/upgrade/.choko/community-version")" = "$CHA_RELEASE"
for image in "$fixture/first/$badge_dir/"*.png; do
    cmp "$image" "$fixture/upgrade/$badge_dir/${image##*/}"
done
cmp "$fixture/upgrade/$menu" "$fixture/first/$menu"
cmp "$fixture/upgrade/$manager" "$fixture/first/$manager"
cmp "$fixture/upgrade/$core_library" "$fixture/first/$core_library"
cmp "$fixture/upgrade/$control_index" "$fixture/first/$control_index"
cmp "$fixture/upgrade/$router" "$fixture/first/$router"
cmp "$fixture/upgrade/$poweroff" "$fixture/first/$poweroff"
cmp "$fixture/upgrade/$portrait" "$fixture/first/$portrait"
for path in $maintenance_files; do
    cmp "$fixture/upgrade/$path" "$fixture/first/$path"
done
for icon in cha-list-icon-gold.png cha-list-icon-gold-over.png; do
    cmp "$fixture/upgrade/opt/capcom/$icon" "$fixture/first/opt/capcom/$icon"
done
for style in ribbed classic modern; do
    cmp "$fixture/upgrade/$portrait_art/$style.png" "$fixture/first/$portrait_art/$style.png"
done
cmp "$fixture/upgrade/$cps3_builder/build-on-cha.sh" "$fixture/first/$cps3_builder/build-on-cha.sh"
cmp "$fixture/upgrade/$cps3_builder/debian-armhf.tsv" "$fixture/first/$cps3_builder/debian-armhf.tsv"
cmp "$fixture/upgrade/$cps3_builder/save-nvram-on-unload.patch" "$fixture/first/$cps3_builder/save-nvram-on-unload.patch"
test -f "$fixture/upgrade/.cha-v14-backup/fel-verified"
grep -qx 'input_delay 12' "$fixture/upgrade/.choko/boot-settings.conf"
run_install verify-undo "$fixture/upgrade" "$fixture/boot" "$archive"
run_install undo "$fixture/upgrade" "$fixture/boot" "$archive"
cmp "$fixture/upgrade/prior-startup" "$fixture/upgrade/etc/init.d/S20usbcheck"
test ! -e "$fixture/upgrade/usr/sbin/cha-xinput"
test ! -e "$fixture/upgrade/.choko/boot-settings.conf"
test ! -e "$fixture/upgrade/$manager"
test ! -e "$fixture/upgrade/$control_index"
test ! -e "$fixture/upgrade/$core_library"
test ! -e "$fixture/upgrade/$portrait"
for style in ribbed classic modern; do
    test ! -e "$fixture/upgrade/$portrait_art/$style.png"
done
test ! -e "$fixture/upgrade/$cps3_builder/build-on-cha.sh"
test ! -e "$fixture/upgrade/$cps3_builder/debian-armhf.tsv"
test ! -e "$fixture/upgrade/$cps3_builder/save-nvram-on-unload.patch"
cmp "$fixture/original-megadrive" "$fixture/upgrade/$badge_dir/megadrive.png"
test ! -e "$fixture/upgrade/$badge_dir/neogeo.png"
test ! -e "$fixture/upgrade/$badge_dir/arcade-classic.png"
test ! -e "$fixture/upgrade/$badge_dir/console-classic.png"
run_install upgrade "$fixture/upgrade" "$fixture/boot" "$archive"

# Inject an activation failure after earlier files were copied.
mkdir "$fixture/bin"
cat > "$fixture/bin/cp" <<'EOF'
#!/bin/sh
case "$2" in */.cha-v14-stage.*/payload/etc/init.d/S20usbcheck) exit 1;; esac
exec /bin/cp "$@"
EOF
chmod +x "$fixture/bin/cp"
if PATH="$fixture/bin:$PATH" run_install upgrade "$fixture/failed" "$fixture/boot" "$archive"; then
    echo 'An injected activation failure was not caught' >&2
    exit 1
fi
cmp "$fixture/failed/prior-startup" "$fixture/failed/etc/init.d/S20usbcheck"
test ! -e "$fixture/failed/usr/sbin/cha-xinput"
test "$(cat "$fixture/failed/.cha-v14-backup/status")" = undone
test ! -e "$fixture/failed/.cha-v14-backup/fel-verified"

for kind in wrong-loader fel-fail; do
    target="$fixture/$kind"
    if run_install upgrade "$target" "$fixture/boot" "$archive"; then
        echo 'Upgrade succeeded without verified FEL.' >&2
        exit 1
    fi
    cmp "$target/prior-startup" "$target/etc/init.d/S20usbcheck"
    test ! -e "$target/usr/sbin/cha-xinput"
done
test ! -e "$fixture/wrong-loader/.cha-v14-backup"

for kind in first upgrade failed wrong-loader fel-fail; do
    test "$(cat "$fixture/$kind/opt/capcom/assets/games.txt")" = 'owner list'
    test "$(cat "$fixture/$kind/opt/capcom/assets/CP2.png")" = 'stock badge'
    test "$(cat "$fixture/$kind/opt/capcom/assets/retro/bezel1l.png")" = 'stock bezel'
    test "$(cat "$fixture/$kind/usr/share/roms/sentinel.zip")" = 'owner game'
done
echo 'PASS factory and upgrade install, v14 refresh, preference migration, undo, reinstall and failed activation'

(
    . /dev/stdin <<EOF
$(sed '/^case "\$1" in/,$d' "$fixture/first/$poweroff")
EOF
    clear_shutdown_display() { printf '%s\n' clear; }
    mkdir() { :; }
    kill() { [ "$*" = '-15 -1' ] && printf '%s\n' terminate; }
    pidof() { return 1; }
    sync() { printf '%s\n' sync; }
    killallmf poweroff
) > "$fixture/poweroff-sequence"
printf '%s\n' clear terminate clear sync > "$fixture/expected-poweroff"
cmp "$fixture/expected-poweroff" "$fixture/poweroff-sequence"
echo 'PASS installed shutdown hook clears the console before and after stopping the frontend'
