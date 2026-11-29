# Choko Core Manager. Console layout adapted from ChokoGroup Automatic Lists
# games1I.sh (Unlicense), revision 938e932d5fe28a1befc545bc9ec49d9a1d7e901d.
cha_core_matrix_option() {
  local cell="$row:${counts[row]}"
  options[$cell]=$1; captions[$cell]=$2
  if [[ $1 == "$current" ]]; then saved[row]=${counts[row]}; fi
  counts[row]=$((counts[row]+1))
}

cha_core_matrix_read() {
  local file=$1 value
  [[ -f $file && ! -L $file ]] && IFS= read -r value < "$file" && printf '%s\n' "$value"
}

cha_core_matrix_choko_core() {
  local path
  if path=$(cha_core_usb_choko_path "$1" "$2"); then printf '%s\n' "${path##*/}"
  else printf '%s\n' 'CHA built-in core'; fi
}

cha_core_matrix_collect() {
  local i row current name id origin file dir label key fallback
  local -a ids labels origins external external_labels device_cores packs=()
  local -A pack_seen=()
  cha_library_choices
  cha_core_external_choices
  mapfile -t device_cores < <(cha_core_installed "$(cha_core_device_dir)")
  fallback=$(cha_device_core_path) || fallback='CHA built-in core'
  fallback=${fallback##*/}
  for i in "${!ids[@]}"; do
    id=${ids[i]}; origin=${origins[i]}; row=${#titles[@]}
    titles+=("${labels[i]}"); types+=(internal); keys+=("$id"); sources+=("$origin"); scopes+=('')
    counts+=(0); saved+=(0)
    current=$(cha_library_rows L "$id" | cut -f4)
    current=${current#device:}
    cha_core_matrix_option - "Device default [$fallback]"
    cha_core_matrix_option factory 'Built-in factory core'
    for name in "${device_cores[@]}"; do cha_core_matrix_option "$name" "$name"; done
    if [[ ! $current && $origin && $id != main ]]; then
      name=$(cha_core_matrix_choko_core "$(cha_core_device_dir)" "$origin")
      captions[$row:0]="Current legacy core [$name]"
    fi
  done
  for i in "${!external[@]}"; do
    key=${external[i]}; dir=${_cha_core_dirs[$key]}
    [[ ${_cha_core_modes[$key]:-standard} == standard ]] || continue
    file=${_cha_core_files[$key]%.cores.tsv}.default-core
    origin=${file##*/}; origin=${origin%.default-core}
    row=${#titles[@]}
    titles+=("${external_labels[i]}"); types+=(external); keys+=("$file"); sources+=(''); scopes+=("$dir")
    counts+=(0); saved+=(0)
    current=$(cha_core_matrix_read "$file") || current=choko
    name=$(cha_core_matrix_choko_core "$dir" "$origin")
    cha_core_matrix_option choko "Choko default [$name]"
    cha_core_matrix_option device "Device default [$fallback]"
    if [[ $dir == "${CHA_ROOT:-}/mnt/"* ]]; then
      while IFS= read -r name; do cha_core_matrix_option "usb:$name" "USB: $name"; done < <(cha_core_installed "$dir")
      if [[ ! ${pack_seen[$dir]:-} ]]; then packs+=("$dir"); pack_seen[$dir]=1; fi
    fi
    for name in "${device_cores[@]}"; do cha_core_matrix_option "device:$name" "CHA: $name"; done
  done
  while IFS= read -r key; do
    dir=${key%/*}/patches
    if [[ ! ${pack_seen[$dir]:-} ]]; then packs+=("$dir"); pack_seen[$dir]=1; fi
  done < <(cha_usb_tool_paths "${CHA_ROOT:-}/mnt" games1I.sh 'Core Manager for games lists')
  for dir in "${packs[@]}"; do
    row=${#titles[@]}; label=${dir%/*}
    name='(USB) Default core for this pack'
    if ((${#packs[@]}>1)); then name+=" - ${label##*/}"; fi
    titles+=("$name"); types+=(pack); keys+=("$dir"); sources+=(''); scopes+=("$dir")
    counts+=(0); saved+=(0)
    current=$(cha_core_pack_markers "$dir" | LC_ALL=C sort | tail -n 1)
    current=${current##*/}; current=${current%.core.conf}
    name='CHA built-in core'
    if [[ -s $dir/default/fba_libretro.so ]]; then name=default/fba_libretro.so
    elif [[ -s $dir/fba_libretro.so ]]; then name=patches/fba_libretro.so; fi
    cha_core_matrix_option '' "Fallback [$name]"
    while IFS= read -r name; do cha_core_matrix_option "$name" "$name"; done < <(cha_core_installed "$dir")
  done
  selected=("${saved[@]}")
}

cha_core_matrix_save_internal() {
  local id=$1 origin=$2 value=$3
  case $value in
    -|factory) ;;
    *) cha_core_resolve "$(cha_core_device_dir)" "$value" >/dev/null || return 1;;
  esac
  if [[ ! $(cha_library_title "$id") ]]; then
    if [[ $id == main ]]; then cha_library_capture_main || return 1
    else cha_library_capture_legacy "$id" "$origin" || return 1; fi
  fi
  cha_library_edit_field L "$id" '' 4 "$value"
}

cha_core_matrix_save() {
  local row value failed=0
  for row in "${!titles[@]}"; do
    [[ ${selected[row]} != "${saved[row]}" ]] || continue
    value=${options[$row:${selected[row]}]}
    if ! (
      case ${types[row]} in
        internal) cha_library_transaction cha_core_matrix_save_internal "${keys[row]}" "${sources[row]}" "$value";;
        external)
          case $value in
            choko|device) ;;
            *) cha_core_resolve "${scopes[row]}" "$value" >/dev/null || exit 1;;
          esac
          cha_write_core_setting "${keys[row]}" "$value";;
        pack) cha_core_set_pack_default "${keys[row]}" "$value";;
        internal-game)
          if [[ $value != - ]]; then cha_core_assignment_available "${scopes[row]}" "$value" || exit 1; fi
          cha_library_transaction cha_library_edit_field E "${sources[row]}" "${keys[row]}" 5 "$value";;
        external-game)
          if [[ $value ]]; then cha_core_assignment_available "${scopes[row]}" "$value" || exit 1; fi
          cha_core_save "${sources[row]}" "${keys[row]}" "$value";;
        routed-game)
          cha_core_save "${sources[row]}" "${keys[row]}" "$value" routed;;
      esac
    ); then
      cha_message "Could not save ${titles[row]}. Its selected core may be unavailable."
      failed=1
    else
      saved[row]=${selected[row]}
    fi
  done
  return "$failed"
}

cha_core_game_matrix_collect() {
  local kind=$1 list=$2 catalogue=$3 dir source default row core rom title current inherited='' value option origin
  local -a core_values=() core_captions=()
  local -A overrides=() routed=()
  if [[ $kind == internal ]]; then
    dir=$(cha_core_device_dir); source=$list
    default=$(cha_library_rows L "$list" | cut -f4)
    default=$(cha_library_default_core_path "$default") || default='CHA built-in core'
    default=${default##*/}
    inherited=-
    while IFS=$'\t' read -r _ _ _ rom core _; do overrides[$rom]=$core; done < <(cha_library_rows E "$list")
    while IFS= read -r core; do core_values+=("$core"); core_captions+=("$core"); done < <(cha_core_installed "$dir")
    kind=internal-game
  else
    dir=${_cha_core_dirs[$list]}; source=${_cha_core_files[$list]}
    if [[ ${_cha_core_modes[$list]:-standard} == routed ]]; then
      while IFS=$'\t' read -r rom core; do routed[$rom]=$core; done < <(cha_core_routed_choices "$dir")
      default=${routed[default]:-}
      [[ $default ]] || return 1
      while IFS=$'\t' read -r rom core; do overrides[$rom]=$core; done < <(cha_core_read "$source" routed)
      kind=routed-game
    else
      value=$(cha_core_matrix_read "${source%.cores.tsv}.default-core") || value=choko
      origin=${source##*/}; origin=${origin%.cores.tsv}
      case $value in
        device) default=$(cha_device_core_path) || default='CHA built-in core';;
        *) default=$(cha_core_resolve "$dir" "$value") || default=$(cha_core_matrix_choko_core "$dir" "$origin");;
      esac
      default=${default##*/}
      if [[ $dir == "${CHA_ROOT:-}/mnt/"* ]]; then
        while IFS= read -r core; do core_values+=("usb:$core"); core_captions+=("USB: $core"); done < <(cha_core_installed "$dir")
        while IFS= read -r core; do core_values+=("device:$core"); core_captions+=("CHA: $core"); done < <(cha_core_installed "$(cha_core_device_dir)")
      else
        while IFS= read -r core; do core_values+=("$core"); core_captions+=("$core"); done < <(cha_core_installed "$dir")
      fi
      while IFS=$'\t' read -r rom core; do overrides[$rom]=$core; done < <(cha_core_read "$source")
      kind=external-game
    fi
  fi
  if [[ $kind != routed-game ]]; then
    core_values+=(factory); core_captions+=('Built-in factory core')
  fi
  while IFS=$'\t' read -r rom title; do
    row=${#titles[@]}
    titles+=("$title"); types+=("$kind"); keys+=("$rom"); sources+=("$source"); scopes+=("$dir")
    counts+=(0); saved+=(0)
    current=${overrides[$rom]:-$inherited}
    case $kind in
      internal-game) current=${current#device:};;
      external-game)
        if [[ $dir == "${CHA_ROOT:-}/mnt/"* ]]; then
          if [[ $current && $current != factory && $current != *:* ]]; then current=usb:$current; fi
        elif [[ $dir == "$(cha_core_device_dir)" ]]; then current=${current#device:}; fi;;
    esac
    if [[ $kind == routed-game && ${routed[$rom]:-} ]]; then
      cha_core_matrix_option '' "Configured [${routed[$rom]}]"
      cha_core_matrix_option list-default "List default [$default]"
    else
      cha_core_matrix_option "$inherited" "List default [$default]"
      for option in "${!core_values[@]}"; do
        cha_core_matrix_option "${core_values[option]}" "${core_captions[option]}"
      done
    fi
  done < <(cha_core_games "$catalogue")
  selected=("${saved[@]}")
  ((${#titles[@]}))
}

cha_core_matrix_draw_row() {
  local row=$1 text core colour marker='   ' screen_row
  if ((row>=count)); then
    if ((row==count)); then text='SAVE AND EXIT'; else text='EXIT WITHOUT SAVING'; fi
    screen_row=$((top+shown+3+row-count))
    colour='\033[1;93m'
    if ((row==focus)); then colour='\033[1;95m'; marker='>>>'; fi
    printf '\033[10m\033[%d;%dH\033[2K%b%s %s\033[0m' "$screen_row" "$((left+(width-22)/2))" "$colour" "$marker" "$text"
    return
  fi
  ((row>=first && row<first+shown)) || return 0
  colour='\033[1;93m'
  if ((row==focus)); then colour='\033[1;94m'; marker='>>>'; fi
  text=${titles[row]}
  core=${captions[$row:${selected[row]}]}
  printf '\033[%d;%dH%b%b\033[0m%*s\033[%dG%b%b\033[0m' "$((top+2+row-first))" "$left" \
    "$border" "$vertical" "$width" '' "$((left+width+1))" "$border" "$vertical"
  printf '\033[%dG%b%s %.*s\033[0m\033[%dG' "$((left+2))" "$colour" "$marker" \
    "$name_width" "$text" "$((left+name_width+7))"
  if [[ ${selected[row]} != "${saved[row]}" ]]; then printf '\033[30;47m'; else printf '\033[0m'; fi
  printf '[ %.*s ]\033[0m' "$core_width" "$core"
}

cha_core_matrix_draw() {
  local row rule
  local background=${CHA_ROOT:-}/.choko/choko-${_var_screen_resolution:-}.rgba
  local framebuffer=${CHA_ROOT:-}/dev/fb0
  printf -v rule '%*s' "$width" ''
  rule=${rule// /M}
  printf '\033[10m\033[0m\033[H\033[2J\033[?25l'
  if [[ -s $background && -c $framebuffer ]]; then cat "$background" > "$framebuffer" 2>/dev/null || :; fi
  local heading=$matrix_title
  if ((count>limit)); then heading+=" ($((first/limit+1))/$(((count+limit-1)/limit)))"; fi
  local core_heading='CORE FILE TO USE'
  if [[ $matrix_context ]]; then core_heading+=" | $matrix_context"; fi
  printf '\033[%d;%dH     %-*.*s %.*s' "$top" "$left" "$name_width" "$name_width" "$heading" "$core_width" "$core_heading"
  printf '\n\033[%dG%b\033[12mI%s;\033[10m\033[0m' "$left" "$border" "$rule"
  for ((row=first;row<first+shown;++row)); do cha_core_matrix_draw_row "$row"; done
  printf '\033[%d;%dH%b\033[12mH%s<\033[10m\033[0m' "$((top+shown+2))" "$left" "$border" "$rule"
  cha_core_matrix_draw_row "$count"
  cha_core_matrix_draw_row "$((count+1))"
  printf '\033[%d;%dH  Up/down: Choose %s   Left/right: Change core   Action: Select   Coin: Back' "$((top+shown+6))" "$left" "$matrix_subject"
}

cha_core_matrix_menu() {
  local -a titles=() types=() keys=() sources=() scopes=() counts=() saved=() selected=()
  local -A captions=() options=()
  cha_core_matrix_collect
  cha_core_matrix_run 'CHOKO CORE MANAGER' list
}

cha_core_game_matrix_menu() {
  local -a titles=() types=() keys=() sources=() scopes=() counts=() saved=() selected=()
  local -A captions=() options=()
  if cha_core_game_matrix_collect "$@"; then
    cha_core_matrix_run 'CHOKO GAME LIST CORE MANAGER' game "${4:-}"
  else
    cha_message 'No editable games were found. Open the list once to generate its catalogue.'
  fi
}

cha_core_matrix_run() {
  local matrix_title=$1 matrix_subject=$2 matrix_context=${3:-}
  local rows=${_var_screen_rows:-24} columns=${_var_screen_columns:-108}
  [[ $rows =~ ^[1-9][0-9]*$ ]] && ((rows>=10)) || rows=24
  [[ $columns =~ ^[1-9][0-9]*$ ]] && ((columns>=40)) || columns=108
  local count=${#titles[@]} limit=$((rows-8)) focus=0 old=0 first=0 shown top input
  local width=$((columns-4)) left name_width core_width
  local border='\033[1;94m' vertical='\033[12m:\033[10m'
  ((limit<=20)) || limit=20
  ((width<=120)) || width=120
  left=$(((columns-width)/2)); name_width=$((width/2-3)); core_width=$((width-name_width-10))
  shown=$((count<limit?count:limit))
  top=$(((rows-shown-7)/2)); ((top>0)) || top=1
  cha_wait_release || :
  cha_core_matrix_draw
  while :; do
    input=$("${CHA_ROOT:-}/usr/sbin/readjoysticks" j1) || break
    old=$focus
    case $input in
      U) focus=$(((focus+count+1)%(count+2)));;
      D) focus=$(((focus+1)%(count+2)));;
      L) if ((focus<count)); then selected[focus]=$(((selected[focus]+counts[focus]-1)%counts[focus])); fi;;
      R|0|1|2|3|4|5|6)
        if ((focus<count)); then selected[focus]=$(((selected[focus]+1)%counts[focus]))
        elif [[ $input != R ]]; then
          if ((focus==count+1)) || cha_core_matrix_save; then break; fi
          cha_core_matrix_draw
        fi;;
      7) break;;
      *) continue;;
    esac
    if ((focus<count && (focus<first || focus>=first+shown))); then
      first=$((focus/limit*limit))
      shown=$((count-first<limit?count-first:limit))
      top=$(((rows-shown-7)/2)); ((top>0)) || top=1
      cha_core_matrix_draw
    else
      if ((old!=focus)); then cha_core_matrix_draw_row "$old"; fi
      cha_core_matrix_draw_row "$focus"
    fi
  done
  cha_wait_release || :
  cha_menu_invalidate
}
