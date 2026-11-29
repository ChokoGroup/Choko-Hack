# Shared preferences for Choko 13.3. Paths may be prefixed for isolated tests.
CHA_ROOT=${CHA_ROOT:-}
cha_log() {
  [ -f "$CHA_ROOT/run/cha-diagnostic-mode" ] || return 0
  mkdir -p "$CHA_ROOT/opt/capcom/diagnostics"
  printf '[Choko preferences] %s\n' "$*" >> "$CHA_ROOT/opt/capcom/diagnostics/boot-preferences.log"
}
cha_flag_path() {
  case "$1" in
    wifi) printf '%s/.choko/wifi-disabled' "$CHA_ROOT";;
    auto) printf '%s/.choko/auto-joystick-disabled' "$CHA_ROOT";;
    launcher) printf '%s/.choko/launcher-visible' "$CHA_ROOT";;
    *) return 1;;
  esac
}
cha_enabled() { _cha_flag=$(cha_flag_path "$1") || return 1; [ ! -f "$_cha_flag" ]; }
cha_set_enabled() {
  _cha_flag=$(cha_flag_path "$1") || return 1
  case "$2" in
    on) rm -f "$_cha_flag";;
    off) mkdir -p "$CHA_ROOT/.choko" && touch "$_cha_flag";;
    *) return 1;;
  esac
}
cha_wifi_stop() {
  # 8188eu is the CHA's removable Realtek WLAN module. Removing it prevents
  # the native scanner from bringing the radio back up behind the switch.
  "$CHA_ROOT/sbin/ifdown" wlan0 >/dev/null 2>&1 || :
  "$CHA_ROOT/usr/bin/killall" -q wpa_supplicant >/dev/null 2>&1 || :
  if [ -d "$CHA_ROOT/sys/module/8188eu" ]; then
    "$CHA_ROOT/sbin/rmmod" 8188eu >/dev/null 2>&1 || :
  fi
  if [ -e "$CHA_ROOT/sys/class/net/wlan0" ]; then
    cha_log 'Wi-Fi stop incomplete; network starts remain blocked'
    return 1
  fi
  cha_log 'Wi-Fi radio disabled'
}
cha_wifi_load() {
  [ -e "$CHA_ROOT/sys/class/net/wlan0" ] && return 0
  "$CHA_ROOT/sbin/modprobe" 8188eu >/dev/null 2>&1 || return 1
  _cha_wait=0
  while [ ! -e "$CHA_ROOT/sys/class/net/wlan0" ] && [ "$_cha_wait" -lt 30 ]; do
    sleep 0.1; _cha_wait=$((_cha_wait+1))
  done
  [ -e "$CHA_ROOT/sys/class/net/wlan0" ]
}
cha_hdmi_disconnected() {
  _cha_seen=0
  for _cha_status in "$CHA_ROOT"/sys/class/drm/*HDMI*/status; do
    [ -r "$_cha_status" ] || continue
    _cha_seen=1
    IFS= read -r _cha_state < "$_cha_status"
    [ "$_cha_state" = disconnected ] || return 1
  done
  [ "$_cha_seen" = 1 ]
}
cha_joystick_running() { pidof js2hid2 cha-xinput >/dev/null; }
cha_usb_configured() {
  _cha_udc_file="$CHA_ROOT/sys/kernel/config/usb_gadget/capcom_home_arcade/UDC"
  if pidof cha-xinput >/dev/null; then _cha_udc_file="$CHA_ROOT/run/cha-xinput.udc"; fi
  [ -r "$_cha_udc_file" ] || return 1
  IFS= read -r _cha_udc < "$_cha_udc_file"
  case "$_cha_udc" in ''|*[!a-zA-Z0-9_.:-]*) return 1;; esac
  [ -r "$CHA_ROOT/sys/class/udc/$_cha_udc/state" ] || return 1
  IFS= read -r _cha_state < "$CHA_ROOT/sys/class/udc/$_cha_udc/state"
  [ "$_cha_state" = configured ]
}
cha_wait_usb_joystick() {
  _cha_poll=0
  while [ "$_cha_poll" -lt 12 ]; do
    cha_hdmi_disconnected || return 1
    if cha_usb_configured && cha_joystick_running; then
      return 0
    fi
    sleep 0.5; _cha_poll=$((_cha_poll+1))
  done
  return 1
}
cha_auto_joystick() {
  cha_enabled auto || return 1
  # Unknown HDMI status is deliberately conservative: keep normal arcade boot.
  if ! cha_hdmi_disconnected; then
    cha_log 'HDMI connected or status unavailable; keeping arcade mode'
    return 1
  fi
  cha_log 'HDMI disconnected; checking for a USB computer'
  mkdir -p "$CHA_ROOT/run"
  touch "$CHA_ROOT/run/cha-auto-joystick"
  if { "$CHA_ROOT/etc/init.d/S20joystick" start >/dev/null 2>&1 && cha_wait_usb_joystick; } ||
     { [ -r "$CHA_ROOT/run/cha-xinput.udc" ] && cha_hdmi_disconnected &&
       CHA_FORCE_HID=1 "$CHA_ROOT/etc/init.d/S20joystick" restart >/dev/null 2>&1 &&
       cha_wait_usb_joystick; }; then
    "$CHA_ROOT/etc/init.d/S11chokopoweroff" stoplistener >/dev/null 2>&1 || :
    cha_log 'USB computer configured the joystick; automatic mode active'
    cha_wifi_stop || :
    return 0
  fi
  "$CHA_ROOT/etc/init.d/S20joystick" stop >/dev/null 2>&1 || :
  rm -f "$CHA_ROOT/run/cha-auto-joystick"
  cha_log 'No configured USB computer; continuing normal arcade boot'
  return 1
}
cha_wait_release() {
  while [ -x "$CHA_ROOT/usr/sbin/readjoysticks" ]; do
    _cha_buttons=$("$CHA_ROOT/usr/sbin/readjoysticks" j1 j2 -b) || return 1
    [ "$_cha_buttons" != 0000000000000000 ] || return 0
    case "$_cha_buttons" in ''|*[!01]*) return 1;; esac
    sleep 0.1
  done
  return 1
}
