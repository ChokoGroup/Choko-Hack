# Bash helpers for the startup menu and Automatic Lists.
CHA_MAIN_CORE_FILE=/.choko/core-overrides/main.tsv

cha_core_main_title() {
  local title=
  if declare -F cha_library_title >/dev/null; then title=$(cha_library_title main); fi
  if [[ $title ]]; then printf '%s\n' "$title"; return; fi
  if [[ -r /.choko/main-carousel.name ]]; then
    title=$(LC_ALL=C awk 'NR==1 {gsub(/[[:cntrl:]]/, ""); print substr($0,1,55); exit}' /.choko/main-carousel.name)
  fi
  printf '%s\n' "${title:-Main carousel}"
}

cha_core_key() {
  local LC_ALL=C
  [[ $1 =~ ^[a-zA-Z0-9_.-]{1,159}$ && $1 != . && $1 != .. && $1 != default ]]
}

cha_snes_rom_key() {
  cha_core_key "$1" && [[ ${1,,} == *.sfc || ${1,,} == *.smc ]]
}

cha_game_archive_key() {
  cha_core_key "$1" && [[ ${1,,} == *.zip || ${1,,} == *.sfc || ${1,,} == *.smc ]]
}

cha_core_filename() {
  local LC_ALL=C pattern='^[a-zA-Z0-9_. ()+-]+[.]so$'
  [[ $1 =~ $pattern && ${#1} -lt 160 && $1 != router.so ]]
}

cha_core_device_dir() { printf '%s\n' "${CHA_ROOT:-}/.choko/patches"; }

cha_core_reference() {
  case $1 in usb:*|device:*) cha_core_filename "${1#*:}";; *) cha_core_filename "$1";; esac
}

cha_core_resolve() {
  local dir=$1 ref=$2 path
  cha_core_reference "$ref" || return 1
  case $ref in
    usb:*) [[ $dir == "${CHA_ROOT:-}/mnt/"* ]] || return 1; path=$dir/${ref#*:};;
    device:*) path=$(cha_core_device_dir)/${ref#*:};;
    *) path=$dir/$ref;;
  esac
  cha_core_available "$path" && printf '%s\n' "$path"
}

cha_core_games() {
  # Choko's lists have eight fixed fields followed by the title.
  LC_ALL=C awk 'NF >= 9 && $1 !~ /^#/ {
    key=$6; sub(/^.*\//,"",key)
    if (key !~ /^[a-zA-Z0-9_.-]+$/ || length(key)>159 || key=="default" ||
        key=="." || key==".." || seen[key]++) next
    for(i=1;i<=8;i++) sub(/^[[:blank:]]*[^[:blank:]]+[[:blank:]]+/, "")
    gsub(/[[:cntrl:]]/, " ")
    sub(/[[:blank:]]+$/, "")
    print key "\t" $0
  }' "$1"
}

cha_core_choice_valid() {
  if [[ ${2:-} == routed ]]; then [[ $1 == list-default ]]
  else [[ $1 == factory ]] || cha_core_reference "$1"; fi
}

cha_core_read() {
  local file=$1 kind=${2:-} line rom core
  [[ -f $file && ! -L $file ]] || return 0
  while IFS= read -r line || [[ -n $line ]]; do
    line=${line%$'\r'}
    rom=${line%%$'\t'*}; core=${line#*$'\t'}
    cha_core_key "$rom" && cha_core_choice_valid "$core" "$kind" || continue
    printf '%s\t%s\n' "$rom" "$core"
  done < "$file"
}

# Raw console ROMs need a list-level selection or a resolved per-game core.
# The stock arcade fallback cannot load them.
cha_snes_list_core_ready() {
  local catalogue=$1 routes=$2 dir=$3 selected=$4 key ref
  local -A overrides=()
  [[ ! $selected ]] || return 0
  while IFS=$'\t' read -r key ref; do overrides[$key]=$ref; done < <(cha_core_read "$routes")
  while IFS=$'\t' read -r key _; do
    cha_snes_rom_key "$key" || continue
    cha_core_resolve "$dir" "${overrides[$key]:-}" >/dev/null || return 1
  done < <(cha_core_games "$catalogue")
  return 0
}

cha_core_save() (
  local target=$1 rom=$2 core=$3 kind=${4:-} previous_key previous_core temporary
  cha_core_key "$rom" && { [[ -z $core ]] || cha_core_choice_valid "$core" "$kind"; } || return 1
  if [[ $target == "$CHA_MAIN_CORE_FILE" ]]; then
    [[ ! -L ${target%/*} ]] && mkdir -p -- "${target%/*}" || return 1
  fi
  [[ ! -L $target && ( ! -e $target || -f $target ) ]] || return 1
  temporary=$(mktemp "${target}.XXXXXX") || return 1
  trap 'rm -f -- "$temporary"' EXIT
  {
    while IFS=$'\t' read -r previous_key previous_core; do
      if [[ $previous_key != "$rom" ]]; then
        printf '%s\t%s\n' "$previous_key" "$previous_core"
      fi
    done < <(cha_core_read "$target" "$kind")
    if [[ -n $core ]]; then printf '%s\t%s\n' "$rom" "$core"; fi
  } > "$temporary" && mv -f -- "$temporary" "$target" || return 1
  sync
)

cha_core_installed() {
  local dir=$1 path name
  [[ -d $dir ]] || return 0
  while IFS= read -r path; do
    name=${path##*/}
    cha_core_available "$path" && printf '%s\n' "$name"
  done < <(find "$dir" -maxdepth 1 -type f -name '*.so' -print 2>/dev/null | LC_ALL=C sort)
}

cha_core_available() {
  local path=$1 name=${1##*/}
  [[ -f $path && ! -L $path ]] && cha_core_filename "$name" || return 1
  # Ignore helper libraries placed in the core directory.
  LC_ALL=C grep -aFq retro_load_game "$path" && LC_ALL=C grep -aFq retro_api_version "$path"
}

cha_core_factory_source() {
  local root=${CHA_ROOT:-} slot candidate digest
  slot=$root/usr/lib/libretro/fba_libretro.so
  for candidate in "$slot" "$slot.stock-1.71"; do
    [[ -f $candidate && ! -L $candidate ]] || continue
    digest=$(sha256sum -- "$candidate") || continue
    if [[ ${digest%% *} == 8c319ed07e4b0cf234ad34f63522a43312b97338c7cf307426f9c1208e4fcc31 ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

cha_core_assignment_available() {
  if [[ $2 == factory ]]; then cha_core_factory_source >/dev/null
  else cha_core_resolve "$1" "$2" >/dev/null; fi
}

cha_core_preserve_factory() {
  local file=$1 pinned=${CHA_LIST_RUN:-${CHA_ROOT:-}/run}/cha-factory-fba.so source
  [[ -f $file && ! -L $file ]] && awk -F '\t' '$2=="factory" {found=1; exit} END {exit !found}' "$file" || return 0
  [[ -s $pinned && ! -L $pinned ]] && return 0
  [[ ! -e $pinned && ! -L $pinned ]] || return 1
  source=$(cha_core_factory_source) || return 1
  touch "$pinned" || return 1
  if ! mount --bind "$source" "$pinned"; then
    rm -f -- "$pinned"
    return 1
  fi
}

cha_core_config() {
  local list=$1 file=$2 dir=$3 saved_default=$4 factory=${5:-} options=${6:-} rom core path
  local -A games=() seen=() aliases=()
  local -a cores=() routes=()
  while IFS=$'\t' read -r rom _; do games[$rom]=1; done < <(cha_core_games "$list")
  while IFS=$'\t' read -r rom core; do
    [[ ${games[$rom]:-} && ! ${seen[$rom]:-} ]] || continue
    if [[ ! ${aliases[$core]:-} ]]; then
      ((${#cores[@]} < 15)) || continue
      if [[ $core == factory ]]; then
        [[ -s $factory ]] || continue
        path=$factory
      else
        path=$(cha_core_resolve "$dir" "$core") || continue
      fi
      [[ $path != *[[:cntrl:]]* && ${#path} -lt 768 ]] || continue
      aliases[$core]=core${#cores[@]}
      cores+=("${aliases[$core]}=$path")
    fi
    seen[$rom]=1
    routes+=("$rom=${aliases[$core]}")
    ((${#routes[@]} < 255)) || break
  done < <(cha_core_read "$file")
  ((${#routes[@]})) || return 1
  printf '[cores]\nlist-default=%s\n' "$saved_default"
  printf '%s\n' "${cores[@]}"
  printf '\n[routes]\ndefault=list-default\n'
  printf '%s\n' "${routes[@]}"
  if [[ -f $options && ! -L $options ]]; then
    local option value count=0
    local -A written=()
    while IFS=$'\t' read -r rom option value; do
      cha_core_key "$rom" || continue
      [[ ${seen[$rom]:-} && $option =~ ^[a-zA-Z0-9_.-]{1,191}$ && $value =~ ^[a-zA-Z0-9_.+-]{1,255}$ ]] || continue
      [[ ! ${written[$rom,$option]:-} ]] || continue
      printf '\n[options:%s]\n%s=%s\n' "$rom" "$option" "$value"
      written[$rom,$option]=1
      ((++count<512)) || break
    done < "$options"
  fi
}

cha_core_activate() {
  local list=$1 file=$2 dir=$3 options=${4:-} root=${CHA_ROOT:-}
  local runtime=${CHA_LIST_RUN:-$root/run}
  local work=$runtime/cha-game-cores slot=$root/usr/lib/libretro/fba_libretro.so
  local router=$root/opt/capcom/core-router/router.so
  [[ -s $file && ! -L $file && -f $list && -r $router && -r $slot ]] || return 0
  [[ ! $slot -ef $router ]] || return 0
  mkdir -- "$work" || return 0
  if ! cha_core_config "$list" "$file" "$dir" "$work/default.so" "$runtime/cha-factory-fba.so" "$options" > "$work/routes.pending" ||
     ! touch "$work/default.so" || ! mount --bind "$slot" "$work/default.so"; then
    rm -f -- "$work/routes.pending" "$work/default.so"
    rmdir -- "$work"
    return 0
  fi
  if ! mount --bind "$router" "$slot"; then
    umount "$work/default.so" || return 0
    rm -f -- "$work/routes.pending" "$work/default.so"
    rmdir -- "$work"
  else
    # The launcher runs in another process. Publish the config only after both binds succeed.
    if ! mv -- "$work/routes.pending" "$work/routes.conf"; then
      umount "$slot" && umount "$work/default.so" || return 0
      rm -f -- "$work/routes.pending" "$work/default.so"
      rmdir -- "$work"
    fi
  fi
  return 0
}

cha_core_manage_list() {
  local title=$1 list=$2 file=$3 dir=$4 mode=${5:-} rom name core choice game_row=0 core_row i text
  local -a roms=() games=() labels=() cores=() core_labels=()
  local -A saved=()
  while IFS=$'\t' read -r rom name; do
    roms+=("$rom"); games+=("$name")
  done < <(cha_core_games "$list")
  ((${#games[@]})) || { cha_message 'This list has no editable games.'; return; }
  if [[ $dir == "${CHA_ROOT:-}/mnt/"* ]]; then
    while IFS= read -r core; do cores+=("usb:$core"); core_labels+=("USB: $core"); done < <(cha_core_installed "$dir")
    while IFS= read -r core; do cores+=("device:$core"); core_labels+=("CHA: $core"); done < <(cha_core_installed "$(cha_core_device_dir)")
  else
    while IFS= read -r core; do cores+=("$core"); core_labels+=("$core"); done < <(cha_core_installed "$dir")
  fi
  cores+=(factory); core_labels+=('Built-in factory core')
  while :; do
    saved=()
    while IFS=$'\t' read -r rom core; do
      if [[ ! ${saved[$rom]:-} ]]; then saved[$rom]=$core; fi
    done < <(cha_core_read "$file")
    labels=()
    for ((i=0;i<${#games[@]};i++)); do
      text=${saved[${roms[i]}]:-List default}
      if [[ $text == factory ]]; then text='Built-in factory core'; fi
      labels+=("${games[i]:0:34} [${text:0:27}]")
    done
    if [[ $mode != single ]]; then
      CHA_PICK_PAGED=1 cha_pick "$title" "$game_row" "${labels[@]}" || return 0
      game_row=$CHA_PICK
    fi
    rom=${roms[game_row]}
    core_row=0
    for ((i=0;i<${#cores[@]};i++)); do
      if [[ ${cores[i]} == "${saved[$rom]:-}" || ${cores[i]} == "usb:${saved[$rom]:-}" ||
            device:${cores[i]} == "${saved[$rom]:-}" ]]; then core_row=$((i+1)); break; fi
    done
    if ! cha_pick "${games[game_row]:0:36} (${rom:0:23})" "$core_row" 'Use list default' "${core_labels[@]}"; then
      [[ $mode != single ]] || return 0
      continue
    fi
    choice=$CHA_PICK; core=
    if ((choice)); then core=${cores[choice-1]}; fi
    if [[ $core == factory ]] && ! cha_core_factory_source >/dev/null; then
      cha_message 'The built-in factory core could not be verified.'
      continue
    fi
    cha_core_save "$file" "$rom" "$core" || cha_message 'Could not save the core selection.'
    [[ $mode != single ]] || return 0
  done
}

cha_core_external_choices() {
  local i key title catalogue
  local -A managed_catalogues=()
  while IFS=$'\t' read -r _ catalogue; do managed_catalogues[$catalogue]=1; done < <(cha_library_legacy_catalogues)
  external=(); external_labels=()
  cha_build_lists
  for ((i=0;i<${#_array_menu_lists_names[@]};i++)); do
    key=${_array_menu_lists_exec_paths[i]}
    catalogue=${_cha_core_lists[$key]:-}
    [[ $catalogue ]] || continue
    if declare -p _cha_library_list_ids >/dev/null 2>&1 && [[ ${_cha_library_list_ids[$key]:-} ]]; then continue; fi
    [[ $key != '""' && ! ${managed_catalogues[$catalogue]:-} ]] || continue
    title=${_array_menu_lists_names[i]}
    if ((i<_var_menu_USB_number_of_lines)); then title="(USB) $title"; fi
    external_labels+=("$title"); external+=("$key")
  done
}

cha_core_edit_external() {
  local key=$1 title=$2
  while :; do
    if [[ ${_cha_core_modes[$key]:-} == preset ]]; then
      cha_message 'This list is a fixed emulator profile.'
      return 0
    elif [[ ${_cha_core_modes[$key]:-} == routed ]]; then
      cha_pick "$title" 0 'Choko Game List Core Manager' 'Edit per-game cores' || return 0
      case $CHA_PICK in
        0) cha_core_game_matrix_menu external "$key" "${_cha_core_lists[$key]}" "$title";;
        1) cha_core_manage_routed "$title" "${_cha_core_lists[$key]}" "${_cha_core_files[$key]}" "${_cha_core_dirs[$key]}";;
      esac
    elif cha_pick "$title" 0 'Choko Game List Core Manager' 'Edit per-game cores' 'Choose list default core'; then
      if ((CHA_PICK == 2)); then
        cha_core_list_default_menu "${_cha_core_files[$key]}" "${_cha_core_dirs[$key]}"
      elif [[ ! -f ${_cha_core_lists[$key]} ]]; then
        cha_message 'Open this game list once to generate its catalogue, then return here.'
      elif ((CHA_PICK == 0)); then
        cha_core_game_matrix_menu external "$key" "${_cha_core_lists[$key]}" "$title"
      else
        cha_core_manage_list "$title" "${_cha_core_lists[$key]}" "${_cha_core_files[$key]}" "${_cha_core_dirs[$key]}"
      fi
    else
      return 0
    fi
  done
}

cha_core_register() {
  _cha_core_lists[$1]=$2; _cha_core_files[$1]=$3; _cha_core_dirs[$1]=$4
}

cha_core_register_launcher() {
  local key=$1 descriptor=$2 mode list config extra path
  [[ -f $descriptor && ! -L $descriptor ]] || return 0
  IFS=$'\t' read -r mode list config extra < "$descriptor" || return 0
  [[ -z $extra ]] || return 0
  case $mode in
    standard|preset) [[ -z $config ]] || return 0; config=/.choko/patches;;
    routed) [[ -f $config ]] || return 0;;
    *) return 0;;
  esac
  for path in "$list" "$config"; do
    case $path in /opt/capcom/*|/.choko/*) ;; *) return 0;; esac
    [[ $path == "$(readlink -f -- "$path")" ]] || return 0
  done
  [[ -f $list ]] || return 0
  cha_core_register "$key" "$list" "${descriptor%.core-list}.sh.cores.tsv" "$config"
  _cha_core_modes[$key]=$mode
}

cha_core_routed_choices() {
  LC_ALL=C awk '
    /^\[/ { active = ($0 == "[routes]"); next }
    active && /^[A-Za-z0-9_.-]+=[A-Za-z0-9_.-]+$/ {
      split($0, pair, "="); route[pair[1]]=pair[2]
    }
    END {
      if (!("default" in route)) exit 1
      print "default\t" route["default"]
      for (key in route) if (key!="default" && route[key]!=route["default"]) print key "\t" route[key]
    }' "$1"
}

cha_core_manage_routed() {
  local title=$1 list=$2 file=$3 config=$4 rom name core text row=0 selected i
  local -a keys=() names=() labels=()
  local -A configured=() saved=()
  while IFS=$'\t' read -r rom core; do configured[$rom]=$core; done < <(cha_core_routed_choices "$config")
  [[ ${configured[default]:-} ]] || { cha_message 'This list has no readable default core.'; return; }
  while IFS=$'\t' read -r rom name; do keys+=("$rom"); names+=("$name"); done < <(cha_core_games "$list")
  ((${#keys[@]})) || return 0
  while :; do
    saved=(); labels=()
    while IFS=$'\t' read -r rom core; do saved[$rom]=$core; done < <(cha_core_read "$file" routed)
    for ((i=0;i<${#keys[@]};i++)); do
      rom=${keys[i]}; text=${configured[$rom]:-${configured[default]}}
      if [[ ${saved[$rom]:-} ]]; then text=${configured[default]}; fi
      labels+=("${names[i]:0:42} [$text]")
    done
    CHA_PICK_PAGED=1 cha_pick "$title" "$row" "${labels[@]}" || return 0
    row=$CHA_PICK; rom=${keys[row]}
    if [[ ! ${configured[$rom]:-} ]]; then
      cha_message 'This game currently uses the list default.'
      continue
    fi
    selected=0
    if [[ ${saved[$rom]:-} ]]; then selected=1; fi
    cha_pick "${names[row]:0:46}" "$selected" "Keep configured core (${configured[$rom]})" \
      "Use list default (${configured[default]})" || continue
    core=
    if ((CHA_PICK)); then core=list-default; fi
    cha_core_save "$file" "$rom" "$core" routed || cha_message 'Could not save the core selection.'
  done
}

cha_core_routed_config() {
  local list=$1 file=$2 config=$3 rom core
  local -A games=() configured=()
  while IFS=$'\t' read -r rom core; do configured[$rom]=$core; done < <(cha_core_routed_choices "$config")
  [[ ${configured[default]:-} ]] || return 1
  while IFS=$'\t' read -r rom _; do games[$rom]=1; done < <(cha_core_games "$list")
  awk -f "${CHA_ROOT:-}/opt/capcom/core-router/effective-routes.awk" "$config" <(
    while IFS=$'\t' read -r rom core; do
      if [[ ${games[$rom]:-} && ${configured[$rom]:-} ]]; then
        printf '%s=%s\n' "$rom" "${configured[default]}"
      fi
    done < <(cha_core_read "$file" routed)
  )
}

cha_core_activate_routed() {
  local list=$1 file=$2 config=$3 root=${CHA_ROOT:-} runtime
  [[ -s $file && -f $config && $list -ef $root/opt/capcom/assets/games.txt ]] || return 0
  [[ $root/usr/lib/libretro/fba_libretro.so -ef $root/opt/capcom/core-router/router.so ]] || return 0
  runtime=$(mktemp "$root/run/cha-list-routes.XXXXXX") || return 0
  if cha_core_routed_config "$list" "$file" "$config" > "$runtime" && ! cmp -s "$runtime" "$config"; then
    mount --bind "$runtime" "$config" || :
  fi
  rm -f -- "$runtime"
}

cha_core_launch_main() {
  local selected root=${CHA_ROOT:-}
  if declare -F cha_library_title >/dev/null && [[ $(cha_library_title main) ]]; then
    if cha_library_launch main; then return 0; fi
  fi
  cha_core_preserve_factory "$root$CHA_MAIN_CORE_FILE" || :
  if selected=$(cha_device_core_path); then cha_bind_core "$selected" || :; fi
  cha_core_activate "$root/opt/capcom/assets/games.txt" "$root$CHA_MAIN_CORE_FILE" "$(cha_core_device_dir)"
}

cha_core_launch_list() {
  local key=$1 selected=${2:-}
  [[ ${_cha_core_lists[$key]:-} ]] || return 0
  case ${_cha_core_modes[$key]:-standard} in
    preset) ;;
    routed) cha_core_activate_routed "${_cha_core_lists[$key]}" "${_cha_core_files[$key]}" "${_cha_core_dirs[$key]}";;
    *)
      if [[ -n $selected ]]; then cha_bind_core "$selected" || :; fi
      local core_file=${_cha_core_files[$key]}
      cha_core_activate /opt/capcom/assets/games.txt "$core_file" "${_cha_core_dirs[$key]}" "${core_file%.cores.tsv}.core-options.tsv";;
  esac
}
