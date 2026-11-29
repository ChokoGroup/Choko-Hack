#!/bin/sh
BB=/bin/busybox
export PATH=/bin

hold() {
    while :; do "$BB" sleep 15; done
}

status_device() {
    "$BB" insmod /modules/configfs.ko &&
    "$BB" insmod /modules/libcomposite.ko &&
    "$BB" insmod /modules/usb_f_hid.ko &&
    "$BB" mkdir -p /sys/kernel/config &&
    "$BB" mount -t configfs none /sys/kernel/config || return 1
    set -- "$1" /sys/class/udc/*
    [ "$#" -eq 2 ] && [ -e "$2" ] || return 1
    status=$1
    controller=${2##*/}
    g=/sys/kernel/config/usb_gadget/cha_xinput_status
    "$BB" mkdir -p "$g"
    (
        set -e
        cd "$g"
        echo 0x1d6b > idVendor
        echo 0x0104 > idProduct
        echo 0x0215 > bcdDevice
        "$BB" mkdir -p strings/0x409 functions/hid.status configs/c.1
        # Keep the failure stage readable even on hosts with USB string caching.
        echo "CHA-XINPUT-$status" > strings/0x409/serialnumber
        echo "CHA XInput: $status" > strings/0x409/product
        echo 64 > functions/hid.status/report_length
        "$BB" printf '\006\000\377\011\001\241\001\025\000\046\377\000\165\010\225\100\011\001\201\002\300' > functions/hid.status/report_desc
        "$BB" ln -s "$g/functions/hid.status" configs/c.1/hid.status
        echo "$controller" > UDC
    )
}

fail() {
    echo "CHA XInput probe: $*"
    "$BB" dmesg | "$BB" tail -n 12
    status_device "$1" || :
    hold
}

"$BB" mount -t proc proc /proc || fail "Could not mount proc"
"$BB" mount -t sysfs sysfs /sys || fail "Could not mount sysfs"
"$BB" mount -t devtmpfs devtmpfs /dev || fail "Could not mount devtmpfs"
exec >/dev/console 2>&1
echo "CHA XInput one-player RAM test"

# The local test only reuses the existing FEL helper after its bootloader check.
# If the loader is unknown, the test stays in RAM until a manual power cycle.
(
    "$BB" sleep 120
    if /bin/reboot-fel-check; then
        "$BB" reboot -f
        "$BB" devmem 0x01f00104 32 0
    fi
) &

set -- /sys/devices/platform/soc/1c19000.usb/musb-hdrc.*.auto/mode
[ "$#" -eq 1 ] && [ -w "$1" ] || fail NO_ROLE
echo peripheral > "$1" || fail ROLE_SWITCH

for attempt in 1 2 3 4 5; do
    set -- /sys/class/udc/*
    [ "$#" -eq 1 ] && [ -e "$1" ] && break
    "$BB" sleep 1
done
[ "$#" -eq 1 ] && [ -e "$1" ] || fail NO_UDC
udc=${1##*/}
driver=$("$BB" sed -n 's/^USB_UDC_NAME=//p' "$1/uevent")
[ -n "$driver" ] || fail NO_UDC_DRIVER

"$BB" insmod /modules/raw_gadget.ko || fail MODULE_REJECTED
profile=auto-p1
[ ! -e /dual-profile ] || profile=auto-dual
/bin/cha-xinput-probe "$driver" "$udc" "$profile" >/probe.log 2>&1 &
pid=$!

# A successful enumeration leaves the controller running for the play test.
for attempt in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    if "$BB" grep -q '^XInput gamepad configured' /probe.log; then
        wait "$pid" && fail PROBE_DISCONNECTED
    fi
    if ! kill -0 "$pid" 2>/dev/null; then
        wait "$pid"
        result=$?
        "$BB" cat /probe.log
        if "$BB" grep -q '^Bind Raw Gadget' /probe.log; then fail "RAW_BIND_$result"; fi
        if "$BB" grep -q '^Initialize Raw Gadget' /probe.log; then fail RAW_INIT_FAILED; fi
        if "$BB" grep -q '^USB control request' /probe.log; then fail CONTROL_FAILED; fi
        fail PROBE_EXITED
    fi
    "$BB" sleep 1
done
kill -TERM "$pid" 2>/dev/null || :
wait "$pid" || :
"$BB" cat /probe.log
if "$BB" grep -q '^USB controller bound' /probe.log; then fail HOST_DID_NOT_CONFIGURE; fi
fail NO_RAW_CONNECT_EVENT
