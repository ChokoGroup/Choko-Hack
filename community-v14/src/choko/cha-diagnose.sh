#!/bin/sh
cd /opt/capcom || exit 1
if [ -z "${CHA_LIST_RUN:-}" ] && [ "${CHA_LIST_RECOVERY:-0}" != 1 ] && [ -s /run/cha-carousel/catalogue.sh ]; then
  exec /opt/capcom/choko-list-switch.sh
fi
list_run=${CHA_LIST_RUN:-/run}
if [ -f "$list_run/cha-game-cores/routes.conf" ]; then
  CHA_ROUTER_CONFIG="$list_run/cha-game-cores/routes.conf"
  export CHA_ROUTER_CONFIG
fi
if [ -f "$list_run/cha-library-metadata.tsv" ]; then
  CHA_METADATA_FILE="$list_run/cha-library-metadata.tsv"
  export CHA_METADATA_FILE
fi
CHA_PORTRAIT_BEZEL=ribbed
CHA_FORCE_PORTRAIT_BEZEL=Off
if [ -r /.choko/boot-settings.conf ]; then
  while read -r key value; do
    case "$key:$value" in
      portrait_bezel:ribbed|portrait_bezel:classic|portrait_bezel:modern) CHA_PORTRAIT_BEZEL=$value;;
      force_portrait_bezel:On|force_portrait_bezel:Off) CHA_FORCE_PORTRAIT_BEZEL=$value;;
    esac
  done < /.choko/boot-settings.conf
fi
export CHA_PORTRAIT_BEZEL CHA_FORCE_PORTRAIT_BEZEL
preloads=/opt/capcom/cha-online-guard.so:/opt/capcom/cha-native-controls.so:/opt/capcom/cha-carousel-prefs.so:/opt/capcom/cha-metadata/badges.so:/opt/capcom/cha-quick-boot.so
if [ "${CHA_LIST_RELOAD:-0}" = 1 ] && [ -n "${CHA_LIST_SESSION:-}" ] &&
   [ -s "$CHA_LIST_SESSION/loading-frame" ] && [ -r /opt/capcom/cha-kms-handoff.so ]; then
  preloads="/opt/capcom/cha-kms-handoff.so:$preloads"
fi
if [ -f /.choko/performance-overlay ]; then
  preloads="/opt/capcom/cha-performance-overlay.so:$preloads"
fi
if [ ! -f /run/cha-diagnostic-mode ]; then
  ulimit -c 0
. /opt/capcom/cha-quick-boot.env.sh
. /opt/capcom/cha-metadata/env.sh
. /opt/capcom/cha-system-controls.env.sh
  export LD_PRELOAD="$preloads"
  exec ./capcom >/dev/null 2>&1
fi
DIR=/opt/capcom/diagnostics
mkdir -p "$DIR" || exit 1
[ ! -f "$DIR/boot.log" ] || mv -f "$DIR/boot.log" "$DIR/previous-boot.log"
LOG="$DIR/boot.log"
exec >> "$LOG" 2>&1
echo 'CHA startup diagnostic v1'
date
uname -a
cat /proc/cmdline
cat /proc/mounts
cat /proc/meminfo
ls -l /dev/input /dev/fb* /dev/snd
ls -l /opt/capcom/assets/controller.txt
sha256sum /opt/capcom/assets/games.txt /opt/capcom/capcom /usr/lib/libretro/fba_libretro.so
dmesg > "$DIR/kernel-before.log"
cd /opt/capcom || exit 1
ulimit -c 131072
echo '/opt/capcom/diagnostics/capcom.core' > /proc/sys/kernel/core_pattern
echo 0x01 > /proc/self/coredump_filter
. /opt/capcom/cha-quick-boot.env.sh
. /opt/capcom/cha-metadata/env.sh
. /opt/capcom/cha-system-controls.env.sh
LD_PRELOAD="/opt/capcom/sf3-test/perf.so:$preloads" ./capcom &
CAPCOM_PID=$!
(
  i=0
  while kill -0 "$CAPCOM_PID" 2>/dev/null && [ "$i" -lt 60 ]; do
    echo "Sample $i"
    cat /proc/uptime
    grep -E 'MemFree|MemAvailable|SwapFree' /proc/meminfo
    cat /proc/"$CAPCOM_PID"/status
    dmesg | tail -n 30
    sync
    sleep 5
    i=$((i + 1))
  done
) > "$DIR/process-samples.log" 2>&1 &
SAMPLER_PID=$!
trap 'kill "$CAPCOM_PID" "$SAMPLER_PID" 2>/dev/null; wait "$CAPCOM_PID"; exit 0' TERM INT
wait "$CAPCOM_PID"
RESULT=$?
echo "Capcom exited with status $RESULT"
kill "$SAMPLER_PID" 2>/dev/null
dmesg > "$DIR/kernel-after.log"
ps > "$DIR/processes-after.log"
sync
exit "$RESULT"
