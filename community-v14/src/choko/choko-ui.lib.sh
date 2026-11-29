# Bash UI, sourced only by S20usbcheck. Network scripts use the POSIX core library.
cha_apply_settings() {
  _var_wait_for_USB_countdown=$_cha_input_delay
  _var_wait_in_menu_countdown=$_cha_timeout
  _var_stop_countdown_default=N
  [ "$_cha_timeout" != 0 ] || _var_stop_countdown_default=Y
  _var_Golden_UI_easter_egg=$_cha_gold
  _var_menu_font_name=$_cha_font
  _var_wanted_screen_resolution=$_cha_resolution
  _var_persistent_Joystick_Mode=$_cha_persistent
  _var_menu_default_option=$_cha_default_id
}
cha_load_settings() {
  local legacy_usb_delay=7
  _cha_skip_list=Off
  _cha_usb_delay=
  _cha_pause_delay=150
  _cha_portrait_bezel=ribbed
  _cha_force_portrait_bezel=Off
  _cha_input_delay=${_var_wait_for_USB_countdown:-0}
  _cha_timeout=${_var_wait_in_menu_countdown:-10}
  [ "${_var_stop_countdown_default:-N}" != Y ] || _cha_timeout=0
  _cha_gold=${_var_Golden_UI_easter_egg:-random}
  _cha_font=${_var_menu_font_name:-default}
  _cha_resolution=${_var_wanted_screen_resolution:-auto}
  _cha_persistent=${_var_persistent_Joystick_Mode:-No}
  _cha_default_id=${_var_menu_default_option:-none}
  if [ -r "$CHA_ROOT/.choko/boot-settings.conf" ]; then
    while read -r _cha_key _cha_value; do
      case "$_cha_key" in
        skip_games_list) case "$_cha_value" in On|Off) _cha_skip_list=$_cha_value;;esac;;
        usb_delay) [[ $_cha_value =~ ^([0-9]|10)$ ]] && _cha_usb_delay=$_cha_value;;
        wait_for_usb) case "$_cha_value" in On) legacy_usb_delay=8;;Off) legacy_usb_delay=0;;esac;;
        pause_delay) case "$_cha_value" in 50|150|300|500) _cha_pause_delay=$_cha_value;;esac;;
        portrait_bezel) case "$_cha_value" in ribbed|classic|modern) _cha_portrait_bezel=$_cha_value;;esac;;
        force_portrait_bezel) case "$_cha_value" in On|Off) _cha_force_portrait_bezel=$_cha_value;;esac;;
        input_delay|helper_timeout)
          [[ "$_cha_value" =~ ^(0|[1-9][0-9]?)$ ]] || continue
          if [ "$_cha_key" = input_delay ]; then _cha_input_delay=$_cha_value; else _cha_timeout=$_cha_value; fi;;
        gold) case "$_cha_value" in random|always|never) _cha_gold=$_cha_value;; esac;;
        font)
          [[ "$_cha_value" =~ ^[a-zA-Z0-9_-]+$ ]] &&
            [ -f "$CHA_ROOT/usr/share/consolefonts/$_cha_value.psf.gz" ] && _cha_font=$_cha_value;;
        resolution) case "$_cha_value" in auto|720p) _cha_resolution=$_cha_value;; esac;;
        persistent_joystick) case "$_cha_value" in Yes|No) _cha_persistent=$_cha_value;; esac;;
        default_list)
          [[ -n "$_cha_value" && ! "$_cha_value" =~ [[:cntrl:]] ]] && _cha_default_id=$_cha_value;;
      esac
    done < "$CHA_ROOT/.choko/boot-settings.conf"
  fi
  _cha_usb_delay=${_cha_usb_delay:-$legacy_usb_delay}
  cha_apply_settings
}
cha_save_settings() {
  local cfg="$CHA_ROOT/.choko/boot-settings.conf" tmp="$CHA_ROOT/.choko/.boot-settings.conf.tmp"
  {
    printf 'skip_games_list %s\ninput_delay %s\nhelper_timeout %s\ngold %s\nfont %s\nresolution %s\npersistent_joystick %s\ndefault_list %s\n' \
      "$_cha_skip_list" "$_cha_input_delay" "$_cha_timeout" "$_cha_gold" "$_cha_font" "$_cha_resolution" "$_cha_persistent" "$_cha_default_id"
    printf 'pause_delay %s\n' "$_cha_pause_delay"
    printf 'portrait_bezel %s\n' "${_cha_portrait_bezel:-ribbed}"
    printf 'force_portrait_bezel %s\n' "$_cha_force_portrait_bezel"
    printf 'usb_delay %s\n' "$_cha_usb_delay"
    # Preserve the equivalent toggle if this installation is rolled back.
    if [[ $_cha_usb_delay == 0 ]]; then printf 'wait_for_usb Off\n'; else printf 'wait_for_usb On\n'; fi
  } > "$tmp" && chmod 644 "$tmp" && mv -f "$tmp" "$cfg" || return 1
  cha_apply_settings
  sync
}
cha_now() {
  local value rest
  read -r value rest < "$CHA_ROOT/proc/uptime"
  printf '%s\n' "${value%%.*}"
}
cha_message() {
  cha_menu_invalidate
  printf '\033[H\033[2J\n  %s\n\n  Press an action button to return.\n' "$1"
  cha_wait_release || :
  while :; do
    case "$("$CHA_ROOT/usr/sbin/readjoysticks" j1)" in 0|1|2|3|4|5|6|7) cha_wait_release || :;cha_menu_invalidate; return;; esac
  done
}
cha_default_title() {
  local j
  case "$_cha_default_id" in none|__) printf 'Main carousel';return;; esac
  for ((j=0;j<${#_array_menu_lists_names[@]};j++)); do
    getMenuOptionId "${_array_menu_lists_exec_paths[j]}"
    if [ "$_var_menu_option_id" = "$_cha_default_id" ];then printf '%s' "${_array_menu_lists_names[j]}";return;fi
  done
  printf 'Main carousel (saved list unavailable)'
}
cha_set_resolution() {
  local selected=$1 source old=$_cha_resolution
  [ "$selected" != "$old" ] || return 0
  cha_pick 'Apply display change and restart?' 0 'Cancel' 'Apply and restart' || return 0
  [ "$CHA_PICK" = 1 ] || return 0
  if ! bootWritable;then cha_message 'Boot partition is not writable; resolution unchanged.';return 0;fi
  if [ "$selected" = 720p ];then source="$CHA_ROOT/.choko/720p.boot.scr";else source="$CHA_ROOT/.choko/original.boot.scr";fi
  if [ ! -s "$source" ];then cha_message 'Display boot file missing; resolution unchanged.';return 0;fi
  if ! cp "$CHA_ROOT/boot/boot.scr" "$CHA_ROOT/opt/capcom/diagnostics/boot.scr-before-resolution";then
    cha_message 'Could not save the previous display configuration.';return 0
  fi
  if cp "$source" "$CHA_ROOT/boot/.cha-display-new" && cmp -s "$source" "$CHA_ROOT/boot/.cha-display-new" &&
     mv -f "$CHA_ROOT/boot/.cha-display-new" "$CHA_ROOT/boot/boot.scr";then
    _cha_resolution=$selected
    if cha_save_settings;then sync;return 200;fi
    cp "$CHA_ROOT/opt/capcom/diagnostics/boot.scr-before-resolution" "$CHA_ROOT/boot/boot.scr"
    _cha_resolution=$old
  fi
  cha_message 'Could not apply the display change; previous configuration retained.'
  return 0
}
cha_check_updates() {
  local release archive work code
  if ! cha_enabled wifi;then cha_message 'Wi-Fi is Off. Enable it before checking for updates.';return 0;fi
  printf '\033[H\033[2J\n  Checking Choko updates...\n'
  CHA_NO_CLOCK_SYNC=1 "$CHA_ROOT/etc/init.d/S40network" restart >/dev/null 2>&1
  release=$("$CHA_ROOT/.choko/busybox" timeout 20 "$CHA_ROOT/.choko/busybox" wget -q -O - 'https://api.github.com/repos/ChokoGroup/Choko-Hack/releases/latest')
  release=${release#*\"tag_name\"*\"v};release=${release%%\"*}
  if [[ ! "$release" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]];then cha_message 'Could not retrieve a Choko release. Check the connection and retry.';return 0;fi
  if isVersionOlder "$release" "$CHOKOVERSION";then cha_message "Installed: $CHOKOVERSION; published: $release. No downgrade offered.";return 0;fi
  cha_pick "Installed $CHOKOVERSION; available $release" 0 'Return to settings' 'Update / reinstall Choko' || return 0
  [ "$CHA_PICK" = 1 ] || return 0
  cha_pick 'Upstream install may replace these custom boot menus. Continue?' 0 'Cancel' 'Install and restart' || return 0
  [ "$CHA_PICK" = 1 ] || return 0
  work="$CHA_ROOT/tmp/CHA_MOD"
  if [ -e "$work" ];then cha_message 'An updater workspace already exists. Restart before retrying.';return 0;fi
  archive="$CHA_ROOT/tmp/Choko.Hack.v${release}.Updater.for.USB.-.copy.CHA_MOD.to.the.root.of.pendisk.zip"
  printf '\033[H\033[2J\n  Downloading Choko %s...\n' "$release"
  if "$CHA_ROOT/.choko/busybox" timeout 300 "$CHA_ROOT/.choko/busybox" wget -q -O "$archive" "https://github.com/ChokoGroup/Choko-Hack/releases/download/v${release}/Choko.Hack.v${release}.Updater.for.USB.-.copy.CHA_MOD.to.the.root.of.pendisk.zip" &&
     "$CHA_ROOT/.choko/busybox" unzip -qo "$archive" -d "$CHA_ROOT/tmp" && [ -f "$work/usb_exec.sh" ];then
    (cd "$work" && sh ./usb_exec.sh);code=$?
    if [ "$code" = 200 ] || [ "$code" = 201 ];then return 200;fi
  fi
  cha_message 'The Choko updater did not complete. Restart before retrying.'
  return 0
}
# Shared menu drawing: clear once on screen changes, repaint only changed rows.
cha_menu_invalidate() { _cha_panel_title=; }
cha_draw_menu_row() {
  local row=$1 selected=$2 label=$3
  printf '\033[%s;1H\033[2K' "$((row+4))"
  if [[ $row == "$selected" ]]; then
    printf '  \033[1;93m> %s\033[0m' "$label"
  else
    printf '    %s' "$label"
  fi
}

cha_draw_menu() {
  local title=$1 selected=$2 i full=0;shift 2
  local -a text=("$@")
  if [ "${_cha_panel_title:-}" != "$title" ] || [ "${#_cha_draw_rows[@]}" != "${#text[@]}" ];then
    full=1
    printf '\033[0m\033[H\033[2J\033[?25l\n  %s\n' "$title"
    printf '\033[%s;1H  Up/down: Choose   Action: Select   Coin: Back' "$((${#text[@]}+5))"
    if [[ ${CHA_PICK_SHOW_PAGE_HINT:-} = 1 ]];then
      printf '\033[%s;1H  Left/right: Change page' "$((${#text[@]}+7))"
    fi
  fi
  for ((i=0;i<${#text[@]};i++));do
    if [ "$full" = 1 ] || [ "${_cha_draw_rows[i]:-}" != "${text[i]}" ] ||
       { [ "$selected" != "${_cha_draw_selected:--1}" ] &&
         { [ "$i" = "$selected" ] || [ "$i" = "${_cha_draw_selected:--1}" ]; }; };then
      cha_draw_menu_row "$i" "$selected" "${text[i]}"
    fi
  done
  _cha_draw_rows=("${text[@]}");_cha_draw_selected=$selected;_cha_panel_title=$title
}
cha_pick() {
  cha_menu_invalidate
  local title=$1 selected=$2;shift 2
  local -a choices=("$@")
  local input count=${#choices[@]} first heading page end pages last page_size=20
  local CHA_PICK_SHOW_PAGE_HINT=0
  ((count)) || return 1
  if [[ ${choices[count-1]} != Back ]]; then
    choices+=(Back); count=$((count+1))
  fi
  # Leave room for the title, controls and page hint at larger console fonts.
  if [[ ${_var_screen_rows:-} =~ ^[1-9][0-9]*$ ]] &&
     ((_var_screen_rows>=9 && _var_screen_rows-7<page_size &&
       (count>page_size || count+5>_var_screen_rows))); then
    page_size=$((_var_screen_rows-7))
  fi
  pages=$(((count+page_size-1)/page_size))
  if ((pages>1)) && [[ ${CHA_PICK_PAGED:-} = 1 ]]; then CHA_PICK_SHOW_PAGE_HINT=1; fi
  last=$(((pages-1)*page_size))
  if ((pages>1 && count-last==1)) && [[ ${choices[count-1]} == Back ]]; then
    last=$((last-1))
  fi
  ((selected>=0 && selected<count)) || selected=0
  cha_wait_release || :
  while :;do
    if ((selected>=last)); then
      page=$((pages-1)); first=$last; end=$count
    else
      page=$((selected/page_size)); first=$((page*page_size)); end=$((first+page_size))
      if ((end>last)); then end=$last; fi
    fi
    heading=$title
    if ((pages>1));then heading="$title ($((page+1))/$pages)";fi
    cha_draw_menu "$heading" "$((selected-first))" "${choices[@]:first:end-first}"
    input=$("$CHA_ROOT/usr/sbin/readjoysticks" j1)
    case "$input" in
      U) selected=$(((selected+count-1)%count));;
      D) selected=$(((selected+1)%count));;
      L) if [[ ${CHA_PICK_PAGED:-} = 1 ]] && ((page>0));then selected=$(((page-1)*page_size));fi;;
      R) if [[ ${CHA_PICK_PAGED:-} = 1 ]] && ((end<count));then selected=$end;fi;;
      7) cha_wait_release || :;cha_menu_invalidate;return 1;;
      0|1|2|3|4|5|6)
        cha_wait_release || :;cha_menu_invalidate
        if [[ ${choices[selected]} == Back ]]; then return 1; fi
        CHA_PICK=$selected;CHA_PICK_ROW=$((selected-first));return 0;;
    esac
  done
}
cha_number() {
  cha_menu_invalidate
  local title=$1 value=$2 maximum=${3:-99} input old=-1
  local choices=$((maximum+1))
  cha_wait_release || :
  printf '\033[H\033[2J\n  %s\n\n\n\n  Up/down: +/-1   Right/left: +/-5\n  Action: Save   Coin: Back\n' "$title"
  while :;do
    if [ "$old" != "$value" ];then printf '\033[4;1H\033[2K  %s seconds' "$value";old=$value;fi
    input=$("$CHA_ROOT/usr/sbin/readjoysticks" j1)
    case "$input" in
      U) value=$(((value+1)%choices));;D) value=$(((value+choices-1)%choices));;
      R) value=$(((value+5)%choices));;L) value=$(((value+choices-5)%choices));;
      7) cha_wait_release || :;cha_menu_invalidate;return 1;;
      0|1|2|3|4|5|6) CHA_NUMBER=$value;cha_wait_release || :;cha_menu_invalidate;return 0;;
    esac
  done
}
cha_usb_list_disks() {
  local disk target
  for disk in "$CHA_ROOT"/sys/block/sd*; do
    [[ -e $disk ]] || continue
    target=$(readlink -f "$disk") || continue
    [[ $target == */usb[0-9]*/* ]] || continue
    printf '%s\n' "${disk##*/}"
  done
}

cha_wait_for_usb_storage() {
  local delay=$1 attempt
  for ((attempt=0;attempt<delay*4;attempt++)); do
    cha_mount_list_usb && return 0
    sleep 0.25
  done
  cha_mount_list_usb || :
}

cha_wait_for_boot_lists() {
  local delay=${_cha_usb_delay:-7}
  [[ ${_cha_boot_lists_waited:-0} == 0 && $delay != 0 ]] || return 0
  case "$1" in
    auto|default|lists) ;;
    *) return 0;;
  esac
  _cha_boot_lists_waited=1
  cha_wait_for_usb_storage "$delay"
}

cha_usb_tool_paths() {
  local root=$1 script=$2 expected=$3 pack file label
  # Use find because the startup script can disable pathname expansion.
  while IFS= read -r file; do
    pack=${file%/*}
    [[ -f $pack/usb_exec.sh && -f $pack/$script && ! -L $pack/$script ]] || continue
    IFS= read -r label < "$file" || [[ -n $label ]] || continue
    [[ ${label%$'\r'} == "$expected" ]] || continue
    printf '%s\n' "$pack/$script"
  done < <(find "$root" -mindepth 2 -maxdepth 2 -name "${script%.sh}.nfo" -type f -print 2>/dev/null | LC_ALL=C sort)
}

cha_run_usb_tool() (
  local script=$1
  shift
  cha_prepare_launch_script "$script"
  cd -- "${script%/*}" || return 1
  cha_run_list_launcher "$script" "$@"
)

cha_boot_usb_update() {
  local folder="${CHA_ROOT:-}/mnt/CHA_MOD"
  cha_wait_for_usb_storage 8
  cha_build_lists
  [[ -d $folder && ! -L $folder &&
     -s $folder/usb_exec.sh && ! -L $folder/usb_exec.sh &&
     -s $folder/hackinstall.tar.xz && ! -L $folder/hackinstall.tar.xz ]] || return 1
  if grep -Fq -- '--boot-update-wait-release' "$folder/usb_exec.sh"; then
    cha_run_usb_tool "$folder/usb_exec.sh" --boot-update-wait-release
    return $?
  fi
  cha_wait_release || return 202
  cha_run_usb_tool "$folder/usb_exec.sh" --boot-update
}

cha_expand_internal_storage() {
  local path result
  local -a installers=() names=()
  cha_build_lists
  while IFS= read -r -d '' path; do
    grep -Fq -- '--helper-expand-storage' "$path" || continue
    installers+=("$path"); names+=("${path#"${CHA_ROOT:-}/mnt/"}")
  done < <(find "${CHA_ROOT:-}/mnt" -mindepth 2 -maxdepth 2 -type f -path '*/CHA_MOD/usb_exec.sh' -print0 2>/dev/null)
  if ((${#installers[@]}==0)); then
    cha_message 'Connect a USB stick with the current CHA_MOD update. The recovery backup is saved to the stick.'
    return 0
  fi
  path=${installers[0]}
  if ((${#installers[@]}>1)); then
    cha_pick 'STORAGE EXPANSION USB' 0 "${names[@]}" || return 0
    path=${installers[CHA_PICK]}
  fi
  if cha_run_usb_tool "$path" --helper-expand-storage; then result=0; else result=$?; fi
  if ((result==200)); then return 200; fi
  cha_menu_invalidate
}

cha_tools_menu() {
  local row=0 path result
  local -a paths=() names=()
  while CHA_PICK_PAGED=1 cha_pick 'TOOLS' "$row" 'Manage cores' 'Import game list from USB' \
    'Import games to internal storage' 'Fetch missing game media' 'Restore Original 16' \
    'Export games to USB' 'Migrate older internal lists' 'Expand internal storage' 'Legacy USB list installer' 'Back'; do
    row=$CHA_PICK
    case $row in
      0) cha_core_library_menu || return $?; continue;;
      1) cha_usb_copy_list_picker; continue;;
      2) cha_library_import_destination; continue;;
      3) cha_list_media_menu || return $?; continue;;
      4) cha_library_restore_menu; continue;;
      5) cha_library_export_menu; continue;;
      6) cha_library_migrate_menu; continue;;
      7) cha_expand_internal_storage || return $?; continue;;
      8) ;;
      *) return 0;;
    esac
    # Reuse the normal USB mount and leave all existing list-picker entries available.
    cha_build_lists
    paths=(); names=()
    while IFS= read -r path; do
      paths+=("$path"); path=${path%/*}; names+=("${path##*/}")
    done < <(cha_usb_tool_paths "${CHA_ROOT:-}/mnt" games1S.sh '(un)Install games in CHA / Download updater')
    if ((${#paths[@]} == 0)); then
      cha_message 'Connect a USB stick with the Choko Automatic Lists pack.'
      continue
    fi
    if ((${#paths[@]} > 1)); then
      cha_pick 'Choose a USB Automatic Lists pack' 0 "${names[@]}" || continue
      path=${paths[CHA_PICK]}
    else
      path=${paths[0]}
    fi
    cha_menu_invalidate
    printf '\033[0m\033[H\033[2J\033[?25l'
    if cha_run_usb_tool "$path"; then result=0; else result=$?; fi
    case $result in
      200|201) return "$result";;
      0|202) ;;
      *) cha_message 'The USB tool could not run.';;
    esac
  done
  return 0
}

cha_eject_usb() {
  local mountpoint="$CHA_ROOT/mnt" source disk
  source=$(awk -v point="$mountpoint" '$2 == point {print $1; exit}' "$CHA_ROOT/proc/mounts")
  if [[ ! $source ]]; then
    cha_message 'No USB drive is mounted.'
    return
  fi
  while IFS= read -r disk; do
    case "$source" in
      "/dev/$disk"|"/dev/$disk"[1-9]*)
        if sync && umount "$mountpoint" 2>/dev/null; then
          _cha_boot_lists_waited=0
          cha_message 'It is safe to remove the USB drive now.'
        else
          cha_message 'The USB drive could not be ejected. Close any tool using it and try again.'
        fi
        return;;
    esac
  done < <(cha_usb_list_disks)
  cha_message 'Could not identify the mounted drive as USB storage.'
}

cha_boot_helper() {
  local row=0 input remaining=$_cha_timeout begin now paused=0 redraw=1 status='' release_pending=1
  local -a labels=('Launch Capcom Home Arcade' 'Select games list' 'Game list manager' 'Tools' 'Settings' 'USB joystick mode' 'Eject USB drive' 'Launch in diagnostic mode' 'System shortcuts' 'Restart' 'Shutdown' 'Reboot into FEL mode' 'Back')
  local -a codes=(0 20 45 46 10 30 48 40 44 200 201 43 0)
  local count=${#labels[@]} result
  cha_menu_invalidate
  [ "$remaining" != 0 ] || paused=1
  while :;do
    if [ "$redraw" = 1 ];then
      cha_draw_menu 'CHOKO STARTUP' "$row" "${labels[@]}"
      printf '\033[%s;1H\033[2K  Up/down: Choose   Action: Select   Coin: Launch CHA' "$((count+5))"
      redraw=0
    fi
    if ((release_pending)); then
      cha_wait_release || return 0
      begin=$(cha_now)
      release_pending=0
    fi
    if [ "$paused" = 1 ];then now='Automatic launch paused.';else now="Launching Capcom Home Arcade in $remaining seconds...";fi
    if [ "$status" != "$now" ];then printf '\033[%s;1H\033[2K  %s' "$((count+7))" "$now";status=$now;fi
    input=$("$CHA_ROOT/usr/sbin/readjoysticks" j1)
    case "$input" in
      U) row=$(((row+count-1)%count));paused=1;redraw=1;;
      D) row=$(((row+1)%count));paused=1;redraw=1;;
      L|R) paused=1;;
      7) cha_wait_release || :;cha_menu_invalidate;return 0;;
      0|1|2|3|4|5|6)
        cha_wait_release || :
        if [ "${codes[row]}" = 43 ]; then
          if cha_pick 'REBOOT INTO FEL MODE' 0 'Cancel' 'Reboot into FEL mode' && [ "$CHA_PICK" = 1 ]; then
            if result=$("$CHA_ROOT/opt/capcom/reboot-fel.sh"); then
              cha_menu_invalidate
              return 200
            fi
            cha_message "${result:-Unable to prepare the FEL reboot.}"
          fi
          paused=1;redraw=1;status=''
        elif [ "${codes[row]}" = 44 ]; then
          cha_system_shortcuts
          paused=1;redraw=1;status=''
        elif [ "${codes[row]}" = 45 ]; then
          cha_library_manager
          paused=1;redraw=1;status=''
        elif [ "${codes[row]}" = 46 ]; then
          if cha_tools_menu; then result=0; else result=$?; fi
          case $result in 47|200|201) return "$result";; esac
          paused=1;redraw=1;status=''
        elif [ "${codes[row]}" = 48 ]; then
          cha_eject_usb
          paused=1;redraw=1;status=''
        else
          cha_menu_invalidate;return "${codes[row]}"
        fi;;
    esac
    if [ "$paused" = 0 ];then
      now=$(cha_now);now=$((_cha_timeout-now+begin));((now>0)) || return 0
      if ((now!=remaining));then remaining=$now;fi
    fi
  done
}
cha_preferences_menu() {
  local page=main row=0 input title result count font_label font_index next_font i
  local overlay="$CHA_ROOT/.choko/performance-overlay" service_off="$CHA_ROOT/.choko/service-menu-off"
  local hid="$CHA_ROOT/.choko/usb-hid" legacy_xinput="$CHA_ROOT/.choko/usb-xinput"
  local -a labels values
  local -a fonts=(default terminus20 terminus22 terminus24 terminus28 terminus32)
  local -a bezel_styles=(ribbed classic modern)
  local -a bezel_labels=('Ribbed cabinet' 'Classic arcade' 'Modern circuit')
  local bezel_index
  cha_wait_release || :;cha_menu_invalidate;cha_build_lists
  while :;do
    labels=()
    if [ "$page" = main ];then
      title='CHOKO SETTINGS'
      labels+=("Default game list: $(cha_default_title)")
      labels+=("Skip games list on normal boot: $_cha_skip_list")
      if cha_enabled launcher;then labels+=('Startup helper: Button combination only');else labels+=('Startup helper: Always show');fi
      if [ -f "$CHA_ROOT/.choko/quick-boot" ];then labels+=('Quick boot: On');else labels+=('Quick boot: Off');fi
      if cha_enabled auto;then labels+=('Automatic USB joystick: On');else labels+=('Automatic USB joystick: Off');fi
      if cha_enabled wifi;then labels+=('Wi-Fi: On');else labels+=('Wi-Fi: Off');fi
      labels+=("Performance overlay: $(cha_overlay_mode "$overlay")" 'Advanced settings' 'Back')
    else
      title='ADVANCED SETTINGS'
      labels+=("Boot input wait: $_cha_input_delay seconds" "USB Delay (s): $_cha_usb_delay")
      if [ "$_cha_timeout" = 0 ];then labels+=('Menu input timeout: No automatic launch');else labels+=("Menu input timeout: $_cha_timeout seconds");fi
      labels+=("In-game menu delay: $_cha_pause_delay ms")
      if [ -f "$service_off" ];then labels+=('Enable game options and service menu: Off');else labels+=('Enable game options and service menu: On');fi
      if [ -f "$CHA_ROOT/.choko/random-start" ];then labels+=('Random starting title: On');else labels+=('Random starting title: Off');fi
      if [ -f "$CHA_ROOT/.choko/mute-scroll" ];then labels+=('Carousel scrolling sound: Off');else labels+=('Carousel scrolling sound: On');fi
      case "$_cha_font" in
        default) font_label=Default;;
        terminus*) font_label="${_cha_font#terminus} px";;
        *) font_label=$_cha_font;;
      esac
      labels+=("Screen font size: $font_label" "Golden UI: $_cha_gold" "Display resolution: $_cha_resolution")
      labels+=("Remember manual joystick mode: $_cha_persistent")
      if [ -f "$hid" ];then labels+=('USB joystick protocol: Standard HID');else labels+=('USB joystick protocol: XInput');fi
      if [ -f "$CHA_ROOT/.choko/swapusbjoysticks" ];then labels+=('Swap USB player 1 / 2: Yes');else labels+=('Swap USB player 1 / 2: No');fi
      bezel_index=0
      for i in "${!bezel_styles[@]}"; do
        [[ ${bezel_styles[i]} != "$_cha_portrait_bezel" ]] || bezel_index=$i
      done
      labels+=("Portrait bezel: ${bezel_labels[bezel_index]}" "Force Portrait Arcade Bezel: $_cha_force_portrait_bezel" 'Choko update / reinstall' 'Back')
    fi
    count=${#labels[@]};cha_draw_menu "$title" "$row" "${labels[@]}"
    if [[ $page == advanced ]] && ((count+7<=${_var_screen_rows:-99})); then
      printf '\033[%s;1H  Timeout applies to the helper and games list.' "$((count+7))"
    fi
    input=$("$CHA_ROOT/usr/sbin/readjoysticks" j1)
    case "$input" in
      U) row=$(((row+count-1)%count));continue;;
      D) row=$(((row+1)%count));continue;;
      7) if [ "$page" = advanced ];then page=main;row=7;continue;else cha_wait_release || :;cha_menu_invalidate;return 202;fi;;
      L|R|0|1|2|3|4|5|6) ;;
      *) continue;;
    esac
    if [ "$page" = main ];then
      case "$row" in
        0)
          cha_build_lists
          if cha_pick 'Default game list' "$_var_selected_option" "${_array_menu_lists_names[@]}";then
            getMenuOptionId "${_array_menu_lists_exec_paths[CHA_PICK]}";_cha_default_id=$_var_menu_option_id
            cha_save_settings || cha_message 'Unable to save settings.'
          fi;;
        1) if [ "$_cha_skip_list" = On ];then _cha_skip_list=Off;else _cha_skip_list=On;fi;cha_save_settings || cha_message 'Unable to save settings.';;
        2) if cha_enabled launcher;then cha_set_enabled launcher off;else cha_set_enabled launcher on;fi;sync;;
        3) if [ -f "$CHA_ROOT/.choko/quick-boot" ];then rm -f "$CHA_ROOT/.choko/quick-boot";else touch "$CHA_ROOT/.choko/quick-boot";fi;sync;;
        4) if cha_enabled auto;then cha_set_enabled auto off;else cha_set_enabled auto on;fi;sync;;
        5)
          if cha_enabled wifi;then
            cha_set_enabled wifi off
            if ! cha_wifi_stop;then cha_message 'Wi-Fi stop incomplete. Restart to finish disabling it.';fi
          else
            cha_set_enabled wifi on
            printf '\033[14;1H\033[2K  Connecting Wi-Fi...'
            CHA_NO_CLOCK_SYNC=1 "$CHA_ROOT/etc/init.d/S40network" restart >/dev/null 2>&1 || :
            printf '\033[14;1H\033[2K'
          fi;sync;;
        6) cha_overlay_picker "$overlay" "$(cha_overlay_mode "$overlay")";;
        7) page=advanced;row=0;;
        8) cha_wait_release || :;cha_menu_invalidate;return 202;;
      esac
    else
      case "$row" in
        0) if cha_number 'Boot input wait' "$_cha_input_delay";then _cha_input_delay=$CHA_NUMBER;cha_save_settings || cha_message 'Unable to save settings.';fi;;
        1)
          if cha_number 'USB Delay (0 = no wait)' "$_cha_usb_delay" 10; then
            _cha_usb_delay=$CHA_NUMBER
            cha_save_settings || cha_message 'Unable to save settings.'
          fi;;
        2) if cha_number 'Menu input timeout (0 = no automatic launch)' "$_cha_timeout";then _cha_timeout=$CHA_NUMBER;cha_save_settings || cha_message 'Unable to save settings.';fi;;
        3)
          case "$_cha_pause_delay" in
            50) _cha_pause_delay=150;;
            150) _cha_pause_delay=300;;
            300) _cha_pause_delay=500;;
            500) _cha_pause_delay=50;;
          esac
          cha_save_settings || cha_message 'Unable to save settings.';;
        4)
          if [ -f "$service_off" ]; then
            rm -f -- "$service_off" || cha_message 'Unable to enable Game Options.'
          else
            touch "$service_off" || cha_message 'Unable to disable Game Options.'
          fi;;
        5) if [ -f "$CHA_ROOT/.choko/random-start" ];then rm -f "$CHA_ROOT/.choko/random-start";else touch "$CHA_ROOT/.choko/random-start";fi;sync;;
        6) if [ -f "$CHA_ROOT/.choko/mute-scroll" ];then rm -f "$CHA_ROOT/.choko/mute-scroll";else touch "$CHA_ROOT/.choko/mute-scroll";fi;sync;;
        7)
          font_index=-1
          for i in "${!fonts[@]}"; do
            [ "${fonts[i]}" != "$_cha_font" ] || font_index=$i
          done
          for ((i=1;i<=${#fonts[@]};i++)); do
            next_font=${fonts[(font_index+i)%${#fonts[@]}]}
            [ -f "$CHA_ROOT/usr/share/consolefonts/$next_font.psf.gz" ] || continue
            if "$CHA_ROOT/usr/bin/setfont" "$next_font"; then
              _cha_font=$next_font
              cha_menu_invalidate
              cha_save_settings || cha_message 'Unable to save settings.'
            else
              cha_message 'Font could not be applied.'
            fi
            break
          done;;
        8)
          case "$_cha_gold" in always) result=1;;never) result=2;;*) result=0;;esac
          if cha_pick 'Golden UI' "$result" 'Random (1 in 50)' 'Always' 'Never';then
            values=(random always never);_cha_gold=${values[CHA_PICK]};cha_save_settings || cha_message 'Unable to save settings.'
          fi;;
        9)
          if cha_pick 'Display resolution' 0 'Auto' '720p';then
            values=(auto 720p);cha_set_resolution "${values[CHA_PICK]}";result=$?
            [ "$result" != 200 ] || return 200
          fi;;
        10) if [ "$_cha_persistent" = Yes ];then _cha_persistent=No;else _cha_persistent=Yes;fi;cha_save_settings || cha_message 'Unable to save settings.';;
        11)
          if [ ! -f "$hid" ]; then
            touch "$hid" && rm -f "$legacy_xinput" || cha_message 'Unable to select Standard HID.'
          elif [ -x "$CHA_ROOT/usr/sbin/cha-xinput" ] && [ -r "$CHA_ROOT/.choko/xinput/raw_gadget.ko" ]; then
            touch "$legacy_xinput" && rm -f "$hid" || cha_message 'Unable to select XInput.'
          else
            cha_message 'XInput is unavailable on this installation.'
          fi
          sync;;
        12) if [ -f "$CHA_ROOT/.choko/swapusbjoysticks" ];then rm -f "$CHA_ROOT/.choko/swapusbjoysticks";else touch "$CHA_ROOT/.choko/swapusbjoysticks";fi;sync;;
        13)
          if cha_pick 'Portrait bezel' "$bezel_index" "${bezel_labels[@]}" 'Back' && ((CHA_PICK<${#bezel_styles[@]})); then
            _cha_portrait_bezel=${bezel_styles[CHA_PICK]}
            cha_save_settings || cha_message 'Unable to save settings.'
          fi;;
        14)
          if [ "$_cha_force_portrait_bezel" = Off ];then _cha_force_portrait_bezel=On;else _cha_force_portrait_bezel=Off;fi
          cha_save_settings || cha_message 'Unable to save settings.';;
        15) cha_check_updates;result=$?;[ "$result" != 200 ] || return 200;;
        16) page=main;row=7;;
      esac
    fi
    cha_wait_release || :
  done
}


cha_system_shortcuts() {
  cha_menu_invalidate
  printf '\033[H\033[2J  SYSTEM SHORTCUTS\n\n'
  printf '%s\n' \
    '  At boot' \
    '    P1 Start + Coin            Open the Helper' \
    '    P2 Start + Coin            Open the games list' \
    '    P1 A + B + C               Open update confirmation from USB' '' \
    '  In game' \
    '    Start + Coin (one player)  Open the in-game menu' \
    '    P1 Start + Coin + D (0.5s)  Quit game' \
    '    P1 Start + Coin + A (0.5s)  Restart game' \
    '    Hold P1 Start              Open service menu (if enabled)' '' \
    '  In the carousel' \
    '    P2 Left/right              Jump genre in Genre order' '' \
    '  System power and recovery' \
    '    Both Start + Coin (2s)     Restart CHA' \
    '    Both Start + D (2s)        Safe restart' \
    '    Both Coin + D (2s)         Safe shutdown' \
    '    Both Start + Coin + D (2s)  Restart in FEL Mode' \
    '  Both = hold the listed buttons on both players.'
  printf '  Action: Back   Coin: Back'
  cha_wait_release || :
  while :; do
    case "$("$CHA_ROOT/usr/sbin/readjoysticks" j1)" in
      0|1|2|3|4|5|6|7) cha_wait_release || :; break ;;
    esac
  done
  cha_menu_invalidate
}


cha_overlay_mode() {
  if [ ! -f "$1" ]; then printf '%s\n' 'Off'; return; fi
  local mode=''
  IFS= read -r mode < "$1" || :
  if [ "$mode" = Compact ]; then printf '%s\n' 'Compact'; else printf '%s\n' 'Full'; fi
}

cha_overlay_picker() {
  local file=$1 current=$2 row=0 temp
  local -a modes=(Off Compact Full)
  case "$current" in Compact) row=1;; Full) row=2;; esac
  if ! cha_pick 'PERFORMANCE OVERLAY' "$row" "${modes[@]}"; then return; fi
  if [ "$CHA_PICK" = 0 ]; then
    rm -f -- "$file" || cha_message 'Unable to turn the performance overlay off.'
    return
  fi
  temp=$(mktemp "$file.XXXXXX") || { cha_message 'Unable to save the performance overlay setting.'; return; }
  if ! printf '%s\n' "${modes[CHA_PICK]}" > "$temp" || ! mv -f -- "$temp" "$file"; then
    rm -f -- "$temp"
    cha_message 'Unable to save the performance overlay setting.'
  fi
}
