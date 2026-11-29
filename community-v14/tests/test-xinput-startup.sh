#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
startup=$root/src/choko/S20joystick.choko
sh -n "$startup"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
mkdir -p "$fixture"/{run,sys/class/udc/test,bin,boot}
printf '%s\n' 'USB_UDC_NAME=test-driver' > "$fixture/sys/class/udc/test/uevent"
printf '%s\n' 'A new kernel image' > "$fixture/boot/zImage"
touch "$fixture/raw_gadget.ko"
cat > "$fixture/bin/insmod" <<'SH'
#!/bin/sh
printf '%s\n' attempted >> "$FIXTURE/module"
[ "${TEST_REJECT:-0}" = 0 ]
SH
cat > "$fixture/bin/cha-xinput" <<'SH'
#!/bin/sh
echo 'USB controller bound'
sleep 2
SH
chmod +x "$fixture/bin/"*
export FIXTURE=$fixture
_var_xinput_dir=$fixture
_var_musb_mode_file=$fixture/role
paths=(
    -e '$d'
    -e "s|/run/|$fixture/run/|g"
    -e "s|/boot/|$fixture/boot/|g"
    -e "s|/sys/class/|$fixture/sys/class/|g"
    -e "s|/sbin/insmod|$fixture/bin/insmod|g"
    -e "s|/usr/sbin/cha-xinput|$fixture/bin/cha-xinput|g"
    -e "s|/dev/raw-gadget|$fixture/raw-gadget|g"
)
code=$(sed -n '/^xinput_fail() {$/,/^start() {$/p' "$startup" | sed "${paths[@]}")
eval "$code"
start_xinput
test -s "$fixture/run/cha-xinput.udc"
rm "$fixture/boot/zImage"
start_xinput
export TEST_REJECT=1
if start_xinput; then exit 1; fi
test "$(wc -l < "$fixture/module")" -eq 3
grep -Fxq 'The Raw Gadget module did not load.' "$fixture/run/cha-xinput.log"
printf '%s\n' 'PASS XInput attempts module load with an unfamiliar or absent boot image and reports module rejection'
