# The Game List Manager uses the same action and Coin controls as the Helper.
cha_library_enter_name() {
  local title=$1 value=$2 input position index next chars
  local uppercase=1 line last_line= mode last_mode= error=
  position=${#value}
  printf '\033[H\033[2J\033[?25l\n  %s\n\n\n\n\n' "$title"
  printf '  Up/down: Change character   Left/right: Move cursor\n'
  printf '  A: Backspace   B: Space   C: Change case\n'
  printf '  Start: Save   Coin: Cancel\n'
  cha_wait_release || :
  while :; do
    line="${value:0:position}[${value:position:1}]${value:position+1}"
    if [[ $line != "$last_line" ]]; then
      printf '\033[4;1H\033[2K  %s' "$line"
      last_line=$line
    fi
    mode='Case: Lowercase'
    if ((uppercase)); then mode='Case: Uppercase'; fi
    if [[ $error ]]; then mode=$error; fi
    if [[ $mode != "$last_mode" ]]; then
      printf '\033[5;1H\033[2K  %s' "$mode"
      last_mode=$mode
    fi
    input=$("${CHA_ROOT:-}/usr/sbin/readjoysticks" j1)
    case $input in
      U|D)
        if ((uppercase)); then chars='ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.'
        else chars='abcdefghijklmnopqrstuvwxyz0123456789-_.'; fi
        index=0
        next=${value:position:1}
        while ((index<${#chars})) && [[ ${chars:index:1} != "$next" ]]; do index=$((index+1)); done
        if [[ $input == U ]]; then
          if ((index==${#chars})); then index=0; else index=$(((index+1)%${#chars})); fi
        else
          index=$(((index+${#chars}-1)%${#chars}))
        fi
        if ((position<48)); then value=${value:0:position}${chars:index:1}${value:position+1}; fi;;
      L) if ((position)); then position=$((position-1)); fi;;
      R) if ((position<${#value})); then position=$((position+1)); fi;;
      # readjoysticks reports the lower action row (A/B/C) as 3/4/5.
      3) if ((position)); then value=${value:0:position-1}${value:position}; position=$((position-1)); fi;;
      5)
        next=${value:position:1}
        case $next in
          [A-Z]) uppercase=0; value=${value:0:position}${next,,}${value:position+1};;
          [a-z]) uppercase=1; value=${value:0:position}${next^^}${value:position+1};;
          *) uppercase=$((1-uppercase));;
        esac;;
      4)
        if ((${#value}<48)); then
          value="${value:0:position} ${value:position}"
          position=$((position+1))
        fi;;
      6)
        next=$value
        while [[ $next == *' ' ]]; do next=${next% }; done
        if cha_library_name "$next"; then CHA_LIBRARY_NAME=$next; cha_wait_release || :; return 0; fi
        error='Start the name with a letter or number.'
        cha_wait_release || :
        continue;;
      7) cha_wait_release || :; return 1;;
      *) sleep 0.05; continue;;
    esac
    error=
    next=${value:position:1}
    if [[ $next == [A-Z] ]]; then uppercase=1
    elif [[ $next == [a-z] ]]; then uppercase=0; fi
    cha_wait_release || :
  done
}

cha_library_choices() {
  local root=${CHA_ROOT:-} id name file
  ids=(main); labels=("$(cha_library_title main)")
  if [[ ! ${labels[0]} ]]; then labels[0]=$(cha_core_main_title); fi
  origins=(main)
  while IFS=$'\t' read -r _ id name _; do
    [[ $id != main ]] && cha_library_id "$id" || continue
    cha_library_list_deleted "$id" && continue
    ids+=("$id"); labels+=("$name"); origins+=('')
  done < <(cha_library_rows L)
  while IFS=$'\t' read -r name file; do
    id=$(cha_library_legacy_id "$name")
    [[ ! $(cha_library_rows L "$id") ]] || continue
    ids+=("$id"); labels+=("$name"); origins+=("$name")
  done < <(cha_library_legacy_catalogues)
}

cha_library_ensure_list() {
  local id=$1 origin=$2
  [[ ! $(cha_library_title "$id") ]] || return 0
  if [[ $id == main ]]; then
    cha_library_transaction cha_library_capture_main
  else
    cha_library_transaction cha_library_capture_legacy "$id" "$origin"
  fi
}

cha_library_make_id() {
  local hash
  hash=$(printf '%s %s %s\n' "$(date +%s)" "$BASHPID" "$RANDOM" | sha256sum)
  printf '%s\n' "${hash:0:20}"
}

cha_library_error() {
  if [[ $1 == 3 ]]; then
    cha_message 'That list already uses another ROM with the same filename, or the list changed. Review it before retrying.'
  elif [[ $1 == 4 ]]; then
    cha_message 'The lists require different Neo Geo BIOS files. Set a matching BIOS for the destination and retry.'
  else
    cha_message 'Could not save the change. Check free storage and the selected list.'
  fi
}

cha_library_choose_variant() {
  cha_pick "ANOTHER VERSION OF $1 IS IN THIS LIST" 0 'Keep current version' 'Use selected version' &&
    ((CHA_PICK==1))
}

cha_library_choose_rom() {
  local id=$1 selected=${2:-0} key title core path default folder
  local -a labels=()
  local -A overrides=()
  keys=(); games=()
  default=$(cha_library_rows L "$id" | cut -f4)
  default=$(cha_library_default_core_path "$default") || default='Built-in core'
  folder=$(cha_core_device_dir)
  while IFS=$'\t' read -r _ _ _ key core _; do
    if [[ $core != - ]]; then overrides[$key]=$core; fi
  done < <(cha_library_rows E "$id")
  while IFS=$'\t' read -r key title; do
    path=$default
    if [[ ${overrides[$key]:-} == factory ]]; then
      path='Built-in factory core'
    elif [[ ${overrides[$key]:-} ]]; then
      path=$(cha_core_resolve "$folder" "${overrides[$key]}") || path=$default
    fi
    core=${path##*/}
    keys+=("$key"); games+=("$title"); labels+=("${title:0:34} [${core:0:38}]")
  done < <(cha_core_games <(cha_library_catalogue "$id"))
  (("${#keys[@]}")) || { cha_message 'This list is empty.'; return 1; }
  CHA_PICK_PAGED=1 cha_pick 'SELECT A GAME' "$selected" "${labels[@]}"
}

cha_library_manage_game() {
  local id=$1 key=$2 game=$3 row=0
  while cha_pick "$game" "$row" 'Choose game core' 'Button profile' 'Choose system badge' 'Choose genre' \
      'Copy to another list' 'Move to another list' 'Remove from this list'; do
    row=$CHA_PICK
    case $row in
      0) cha_library_core_menu "$id" "$key" "$game";;
      1) cha_library_button_profile_menu "$id" "$key";;
      2) cha_library_tag_menu "$id" "$key" system;;
      3) cha_library_tag_menu "$id" "$key" genre;;
      4) cha_library_transfer_menu "$id" "$key" copy;;
      5) cha_library_transfer_menu "$id" "$key" move;;
      6) cha_library_transaction cha_library_remove_entries "$id" "$key" || cha_library_error 1;;
    esac
    # A move or removal may have taken the game out of this list.
    [[ $(cha_library_row "$id" "$key") ]] || return 0
  done
}

cha_library_import_menu() {
  local id=$1 root=${CHA_ROOT:-} dir pack list key result fetch offer_fetch folder=0 bulk=0
  local -a paths=() labels=() keys=() requested=()
  CHA_ALLOW_ROM_USB=1 cha_build_lists
  while IFS= read -r -d '' dir; do
    [[ -n $(cha_list_rom_keys "$dir") ]] || continue
    paths+=("$dir"); labels+=("(USB) ${dir##*/}")
  done < <(find "$root/mnt" -mindepth 3 -maxdepth 3 -type d -path '*/roms/*' -print0 2>/dev/null)
  if [[ -n $(cha_list_rom_keys "$root/mnt") ]]; then
    paths+=("$root/mnt"); labels+=('(USB) ROMs in the root folder')
  fi
  (("${#paths[@]}")) || { cha_message 'Connect a USB stick containing ROM ZIP or raw SNES files.'; return 0; }
  while cha_pick 'IMPORT FROM USB' "$folder" "${labels[@]}"; do
    folder=$CHA_PICK; dir=${paths[folder]}
    mapfile -t keys < <(cha_list_rom_keys "$dir" | awk 'index($0,"/")==0')
    if ((${#keys[@]}==0)); then
      cha_message 'Put the ROM files directly in this folder and try again.'
      continue
    fi
    fetch=0; offer_fetch=0
    if [[ $dir == "$root/mnt" ]]; then pack=$dir; list=.
    else
      pack=${dir%/roms/*}; list=${dir##*/}
      if cha_enabled wifi && cha_core_wifi_configured; then offer_fetch=1; fi
    fi
    while :; do
      if ((offer_fetch)); then
        cha_pick 'FETCH MISSING GAME MEDIA BEFORE IMPORT?' "$fetch" 'Skip downloads' 'Fetch missing media' || continue 2
        fetch=$CHA_PICK
      fi
      if CHA_PICK_PAGED=1 cha_pick 'CHOOSE ROMS TO IMPORT' 0 'Import all ROMs in this folder' "${keys[@]}"; then break; fi
      if ((!offer_fetch)); then continue 2; fi
    done
    if ((CHA_PICK)); then
      requested=("${keys[CHA_PICK-1]}")
    elif [[ -s $pack/$list.txt ]]; then
      bulk=1
      mapfile -t requested < <(printf '%s\n' "${keys[@]}" | awk '
        FILENAME==ARGV[1] {
          if (NF>=9 && $1!~/^#/) {
            k=$6
            if (k~/^md_[a-z0-9_]+$/) k=substr(k,4) ".zip"
            order[++n]=tolower(k)
          }
          next
        }
        {name[tolower($0)]=$0; discovered[++m]=tolower($0)}
        END {
          for (i=1;i<=n;i++) if (order[i] in name && !seen[order[i]]++) print name[order[i]]
          for (i=1;i<=m;i++) if (!seen[discovered[i]]++) print name[discovered[i]]
        }' "$pack/$list.txt" -)
    else
      bulk=1
      requested=("${keys[@]}")
    fi
    break
  done
  (("${#requested[@]}")) || return 0
  if [[ $list != . ]]; then
    cha_list_add_new_roms "$pack" "$list" || :
    if ((fetch==1)); then
      if cha_download_connect; then
        printf '\033[H\033[2J\n  Fetching game media...\n'
        cha_list_fetch_media "$pack" "$list" > "$pack/media-import.log" 2>&1 ||
          cha_message 'Some downloads could not finish. The ROMs can still be imported.'
      else
        cha_message "$CHA_DOWNLOAD_ERROR"
      fi
    fi
  fi
  printf '\033[H\033[2J\n  Importing games...\n'
  if ((bulk)) && [[ $list != . && ! $(cha_library_rows E "$id") && -s $pack/$list.default-core ]]; then
    local default_core
    IFS= read -r default_core < "$pack/$list.default-core" || default_core=
    if [[ $default_core == usb:* || $default_core == device:* || $default_core == factory ]]; then
      if cha_library_transaction cha_library_import_complete "$id" "$pack" "$list" "${requested[@]}"; then
        cha_message "Imported the complete list with ${#requested[@]} games and its default core."
      else
        cha_message 'The complete list could not be imported. Its catalogue has not been changed.'
      fi
      return 0
    fi
  fi
  local added=0 conflicts=0 failed=0 existing
  for key in "${requested[@]}"; do
    if cha_library_transaction cha_library_import "$id" "$pack" "$list" "$key"; then
      added=$((added+1))
    else
      result=$?
      if ((result==3)); then
        existing=$(cha_library_row "$id" "${key,,}")
        if ((${#requested[@]}==1)) && cha_library_choose_variant "$key" &&
          cha_library_transaction cha_library_replace "$id" "${key,,}" "$existing" cha_library_import "$id" "$pack" "$list" "$key"; then
          added=$((added+1))
        else
          conflicts=$((conflicts+1)); printf '  Filename conflict: %s\n' "$key"
        fi
      else failed=$((failed+1)); printf '  Import failed: %s\n' "$key"; fi
    fi
  done
  cha_message "Present in the list: $added."$'\n  '"Filename conflicts: $conflicts. Other failures: $failed."
}

cha_library_import_destination() {
  local i
  local -a ids labels origins
  cha_library_choices
  i=0
  while CHA_PICK_PAGED=1 cha_pick 'IMPORT TO INTERNAL GAME LIST' "$i" "${labels[@]}"; do
    i=$CHA_PICK
    if cha_library_ensure_list "${ids[i]}" "${origins[i]}"; then
      cha_library_import_menu "${ids[i]}"
    else
      cha_library_error 1
    fi
  done
}

cha_library_transfer_menu() {
  local id=$1 key=$2 mode=$3 to result i existing
  local -a ids labels origins choices=() targets=()
  cha_library_choices
  for i in "${!ids[@]}"; do
    [[ ${ids[i]} != "$id" ]] || continue
    targets+=("$i"); choices+=("${labels[i]}")
  done
  (("${#targets[@]}")) || { cha_message 'Create or duplicate another list first.'; return 0; }
  CHA_PICK_PAGED=1 cha_pick 'DESTINATION GAME LIST' 0 "${choices[@]}" || return 0
  i=${targets[CHA_PICK]}; to=${ids[i]}
  cha_library_ensure_list "$to" "${origins[i]}" || { cha_library_error 1; return 0; }
  if cha_library_transaction cha_library_transfer "$id" "$to" "$key" "$mode"; then
    cha_message "Saved to ${labels[i]}."
  else
    result=$?
    if ((result==3)); then
      existing=$(cha_library_row "$to" "$key")
      if cha_library_choose_variant "$key"; then
        cha_library_transaction cha_library_replace "$to" "$key" "$existing" cha_library_transfer "$id" "$to" "$key" "$mode" ||
          cha_library_error 1
      fi
    else
      cha_library_error "$result"
    fi
  fi
}

cha_library_core_menu() {
  local id=$1 key=${2:-} title=$3 value core folder default current path
  local -a names=() values=(-)
  default=$(cha_library_rows L "$id" | cut -f4)
  folder=$(cha_core_device_dir)
  if [[ $key ]]; then
    path=$(cha_library_default_core_path "$default") || path='Built-in core'
    names=("Use list default [${path##*/}]")
    value=$(cha_library_row "$id" "$key" | cut -f5)
    current=$(cha_core_resolve "$folder" "$value") || current=$path
    names+=('Built-in factory core'); values+=(factory)
    if [[ $value == factory ]]; then current='Built-in factory core'; fi
  else
    path=$(cha_device_core_path) || path='Built-in core'
    names=("Use device default [${path##*/}]" 'Built-in factory core'); values+=(factory)
    value=$default
    current=$(cha_library_default_core_path "$value") || current='Built-in core'
  fi
  value=${value#device:}
  local row=0 i
  while IFS= read -r core; do names+=("$core"); values+=("$core"); done < <(cha_core_installed "$folder")
  for i in "${!values[@]}"; do if [[ ${values[i]} == "$value" ]]; then row=$i; break; fi; done
  core=${current##*/}
  CHA_PICK_PAGED=1 cha_pick "${title:0:26} | Current core [${core:0:40}]" "$row" "${names[@]}" || return 0
  if [[ $key ]]; then
    if [[ ${values[CHA_PICK]} == factory ]] && ! cha_core_factory_source >/dev/null; then
      cha_message 'The built-in factory core could not be verified.'
      return 0
    fi
    cha_library_transaction cha_library_edit_field E "$id" "$key" 5 "${values[CHA_PICK]}" || cha_library_error 1
  else
    cha_library_transaction cha_library_edit_field L "$id" '' 4 "${values[CHA_PICK]}" || cha_library_error 1
  fi
}

cha_library_button_profile_menu() {
  local id=$1 key=$2 catalogue=${3:-} row profile selected=0 i
  local -a profiles=(A B C D E)
  if [[ $catalogue ]]; then row=$(awk -v k="$key" '$6==k {print; exit}' "$catalogue")
  else row=$(cha_library_row "$id" "$key" | cut -f6-); fi
  profile=${row%%[[:blank:]]*}
  for i in "${!profiles[@]}"; do
    if [[ ${profiles[i]} == "$profile" ]]; then selected=$i; break; fi
  done
  cha_pick "BUTTON PROFILE | Current: Profile ${profile:-A}" "$selected" \
    'Profile A' 'Profile B' 'Profile C' 'Profile D' 'Profile E' || return 0
  if [[ $catalogue ]]; then
    cha_usb_set_profile "$catalogue" "$key" "${profiles[CHA_PICK]}" || cha_library_error 1
  else
    cha_library_transaction cha_library_set_button_profile "$id" "$key" "${profiles[CHA_PICK]}" || cha_library_error 1
  fi
}

cha_library_tag_menu() {
  local id=$1 key=$2 kind=$3 catalogue=${4:-} field value i row=0 title current label game
  local -a names values
  if [[ $kind == system ]]; then
    title='SYSTEM BADGE'
    field=5
    names=('Use catalogue system' 'CP System' 'CP System II' 'CP System III' 'Capcom Classic' \
      'Neo Geo' 'Sega Mega Drive' 'Sega System 16' 'Konami' 'Cave' 'Irem M72' 'Irem M82' \
      'Mitchell' 'Arcade Classic' 'Console Classic')
    values=(- cps1 cps2 cps3 capcom neogeo megadrive sega16 konami cave iremm72 iremm82 mitchell arcade-classic console-classic)
  else
    title='GENRE'
    field=6
    names=('Use catalogue genre' "Beat 'em up" "Shoot 'em up" 'Fighter' 'Platformer' 'Puzzle' \
      'Sports' 'Racing' 'RPG' 'Action' 'Adventure' 'Strategy')
    values=(- "${names[@]:1}")
  fi
  value=$(cha_library_rows M "$id" | awk -F '\t' -v k="$key" -v f="$field" '$4==k {print $f; exit}')
  for i in "${!values[@]}"; do if [[ ${values[i]} == "$value" ]]; then row=$i; fi; done
  if [[ $catalogue ]]; then game=$(awk -v k="$key" '$6==k {print; exit}' "$catalogue")
  else game=$(cha_library_row "$id" "$key" | cut -f6-); fi
  current=$(cha_library_metadata "$id" <(printf '%s\n' "$game") 1 |
    cut -f "$((field-3))")
  label=${current:-Unspecified}
  for i in "${!values[@]}"; do
    if [[ ${values[i]} == "$current" ]]; then label=${names[i]}; break; fi
  done
  if ((!row)) && [[ $label != Unspecified ]]; then label+=" (catalogue)"; fi
  CHA_PICK_PAGED=1 cha_pick "$title | Current: $label" "$row" "${names[@]}" || return 0
  if [[ $catalogue ]]; then
    cha_usb_set_tag "$CHA_LIBRARY_STATE" "$key" "$field" "${values[CHA_PICK]}" || cha_library_error 1
  else
    cha_library_transaction cha_library_set_tag "$id" "$key" "$field" "${values[CHA_PICK]}" || cha_library_error 1
  fi
}

cha_library_storage_menu() {
  local from=${1:-} mode=$2 id ref key row title references bytes name i=0 result existing
  local -a records=() labels=() used=()
  while IFS=$'\t' read -r _ ref key _ _ _ _ _ _ row; do
    title=$(cut -d' ' -f9- <<< "$row")
    records+=("$ref"); labels+=("${title:0:30} [$key, ${ref:0:7}]")
  done < <(cha_library_rows G)
  (("${#records[@]}")) || { cha_message 'No imported games are in the shared library.'; return 0; }
  while CHA_PICK_PAGED=1 cha_pick 'INTERNAL GAME STORAGE' "$i" "${labels[@]}"; do
    i=$CHA_PICK; ref=${records[i]}; title=${labels[i]}
    if [[ $mode == add ]]; then
      if cha_library_transaction cha_library_add_stored "$from" "$ref"; then return 0; else result=$?; fi
      if ((result==3)); then
        key=$(cha_library_rows G "$ref" | cut -f3)
        existing=$(cha_library_row "$from" "$key")
        cha_library_choose_variant "$key" || continue
        cha_library_transaction cha_library_replace "$from" "$key" "$existing" cha_library_add_stored "$from" "$ref" ||
          cha_library_error 1
      else
        cha_library_error "$result"
      fi
      return 0
    fi
    used=()
    references=$(cha_library_rows E | awk -F '\t' -v r="$ref" '$3==r')
    while IFS=$'\t' read -r _ id _; do
      [[ $id ]] || continue
      name=$(cha_library_title "$id")
      used+=("Used by: $name")
    done <<< "$references"
    bytes=$(cha_library_delete_bytes "$ref")
    while :; do
      if ((${#used[@]})); then
        CHA_PICK_PAGED=1 cha_pick "$title" "${#used[@]}" "${used[@]}" 'Continue to deletion confirmation' || continue 2
        ((CHA_PICK==${#used[@]})) || continue
      fi
      if cha_pick "DELETE $((bytes/1024)) KiB FROM STORAGE?" 0 'Cancel' 'Remove from all lists and delete unused files' &&
         ((CHA_PICK==1)); then break; fi
      if ((${#used[@]}==0)); then continue 2; fi
    done
    if cha_library_transaction cha_library_delete "$ref" "$references"; then
      cha_message 'Removed the game and its unused files.'
    else
      result=$?; cha_library_error "$result"
    fi
    return 0
  done
}

cha_library_restore_menu() {
  cha_pick 'RESTORE THE 16 FACTORY GAMES?' 0 'Cancel' 'Back up and restore the main carousel' || return 0
  ((CHA_PICK==1)) || return 0
  if cha_library_transaction cha_library_restore; then
    cha_message 'Restored the Original 16. The previous list is backed up.'
  else
    cha_library_error 1
  fi
}

cha_library_legacy_storage_menu() {
  local root=${CHA_ROOT:-} origin item file key title id refs list used
  local -a origins=() labels=() keys=() games=() lists=()
  while IFS=$'\t' read -r origin file; do
    origins+=("$origin"); labels+=("$origin")
  done < <(cha_library_legacy_catalogues)
  ((${#origins[@]})) || { cha_message 'No older Automatic Lists were found.'; return 0; }
  CHA_PICK_PAGED=1 cha_pick 'OLDER INTERNAL STORAGE' 0 "${labels[@]}" || return 0
  origin=${origins[CHA_PICK]}; file=$root/.choko/$origin.txt
  while IFS=$'\t' read -r key title; do
    [[ $key == *.zip && -f $root/usr/share/roms/$origin/$key ]] || continue
    keys+=("$key"); games+=("$title")
  done < <(cha_core_games "$file")
  ((${#keys[@]})) || { cha_message 'No game ROMs remain in this folder.'; return 0; }
  CHA_PICK_PAGED=1 cha_pick 'SELECT A GAME TO DELETE' 0 "${games[@]}" || return 0
  item=$CHA_PICK; key=${keys[item]}; title=${games[item]}
  id=$(cha_library_legacy_id "$origin")
  if ! cha_library_list_deleted "$id" && ! cha_library_ensure_list "$id" "$origin"; then
    cha_message 'This older list uses an unsupported launcher or catalogue format.'
    return 0
  fi
  refs=$(cha_library_legacy_refs "$origin" "$key")
  while IFS=$'\t' read -r _ list _; do
    [[ $list ]] || continue
    used=$(cha_library_title "$list")
    if [[ $used ]]; then lists+=("Used by: $used"); fi
  done <<< "$refs"
  if ((${#lists[@]})); then
    CHA_PICK_PAGED=1 cha_pick "$title" 0 "${lists[@]}" 'Continue to deletion confirmation' || return 0
    ((CHA_PICK==${#lists[@]})) || return 0
  fi
  cha_pick "DELETE $key FROM INTERNAL STORAGE?" 0 'Cancel' 'Remove from all lists and delete unused files' || return 0
  ((CHA_PICK==1)) || return 0
  if cha_library_transaction cha_library_delete_legacy "$origin" "$key" "$refs" "$file"; then
    cha_message 'Removed the game and its unused media.'
  else
    cha_library_error "$?"
  fi
}

cha_library_migrate_menu() {
  local origin file id item title detail log=${CHA_ROOT:-}/.choko/migration-last.log
  local remove='Remove verified old ROM copies'
  local -a origins=() labels=()
  while IFS=$'\t' read -r origin file; do
    id=$(cha_library_legacy_id "$origin")
    cha_library_list_deleted "$id" && continue
    title=$(cha_library_title "$id")
    title=${title:-$origin}
    if [[ $(cha_library_rows X "$origin") ]]; then title+=" (migrated)"; fi
    origins+=("$origin"); labels+=("$title")
  done < <(cha_library_legacy_catalogues)
  ((${#origins[@]})) || { cha_message 'No older Automatic Lists were found.'; return 0; }
  CHA_PICK_PAGED=1 cha_pick 'MIGRATE OLDER INTERNAL LISTS' 0 "${labels[@]}" || return 0
  item=$CHA_PICK; origin=${origins[item]}
  if [[ ! $(cha_library_rows X "$origin") ]]; then
    cha_pick "MOVE ${labels[item]} TO THE SHARED LIBRARY?" 0 'Keep as is' 'Migrate and verify' || return 0
    ((CHA_PICK==1)) || return 0
  fi
  printf '\033[H\033[2J\n  Checking and migrating %s...\n' "$origin"
  if ! cha_library_transaction cha_library_migrate_legacy "$origin" > "$log" 2>&1; then
    detail=$(tail -n 1 "$log" 2>/dev/null)
    cha_message 'Could not migrate this older list. Its original files are still in place.'$'\n  '"${detail:-The migration could not be saved.}"
    return 0
  fi
  cha_pick 'SHARED LIBRARY VERIFIED' 0 'Keep old ROM files for now' "$remove" || return 0
  ((CHA_PICK==1)) || return 0
  cha_draw_menu_row "$CHA_PICK_ROW" "$CHA_PICK_ROW" "$remove [Please wait. Removing old ROMs...]"
  if cha_library_transaction cha_library_prepare_release "$origin"; then
    cha_message 'Shared library active. Verified old ROM copies were removed.'
  else
    cha_message 'The list uses shared storage. Some old files still need to be kept in place.'
  fi
}

cha_library_merge_menu() {
  local destination=$1 source title plan status key core mode result index
  local added existing conflicts missing selected=0 heading
  local -a sources=() names=() ids labels origins choices details=()
  cha_library_choices
  for index in "${!ids[@]}"; do
    [[ ${ids[index]} != "$destination" ]] || continue
    sources+=("$index"); names+=("${labels[index]}")
  done
  ((${#sources[@]})) || { cha_message 'There are no other internal lists to merge.'; return 0; }
  while CHA_PICK_PAGED=1 cha_pick 'MERGE FROM AN INTERNAL LIST' "$selected" "${names[@]}"; do
    selected=$CHA_PICK; index=${sources[selected]}; source=${ids[index]}; title=${labels[index]}
    cha_library_ensure_list "$source" "${origins[index]}" || { cha_library_error 1; continue; }
    plan=$(cha_library_merge_plan "$source" "$destination") || continue
    [[ $plan ]] || { cha_message 'The source list is empty.'; continue; }
    added=0; existing=0; conflicts=0; missing=0; details=()
    while IFS=$'\t' read -r status key core _; do
      case $status in
        new) added=$((added+1));;
        existing) existing=$((existing+1));;
        conflict) conflicts=$((conflicts+1)); details+=("Different ROM: $key");;
      esac
      if [[ $core != - ]] && ! cha_core_assignment_available "$(cha_core_device_dir)" "$core"; then
        missing=$((missing+1)); details+=("$key: unavailable core $core")
      fi
    done <<< "$plan"
    choices=('Cancel' 'Merge and keep destination duplicates')
    if ((existing+conflicts)); then choices+=('Merge and use source for duplicates'); fi
    if ((${#details[@]})); then choices+=('Review conflicts and unavailable cores'); fi
    heading="MERGE $title | New $added, same $existing, conflicts $conflicts, cores missing $missing"
    while CHA_PICK_PAGED=1 cha_pick "$heading" 0 "${choices[@]}"; do
      case ${choices[CHA_PICK]} in
        Cancel) break;;
        'Review conflicts and unavailable cores')
          CHA_PICK_PAGED=1 cha_pick 'MERGE DETAILS' 0 "${details[@]}" || :
          continue;;
        'Merge and use source for duplicates') mode=source;;
        *) mode=keep;;
      esac
      if cha_library_transaction cha_library_merge "$source" "$destination" "$mode" "$plan"; then
        cha_message 'Lists merged. The source list and destination core default are unchanged.'
      else result=$?; cha_library_error "$result"; fi
      return 0
    done
  done
}

cha_library_bios_menu() {
  local id=$1 path selected=0 status='From imported games'
  local -a paths=() labels=()
  if [[ $(cha_library_rows B "$id") ]]; then status='USB BIOS installed'; fi
  CHA_ALLOW_ROM_USB=1 cha_build_lists
  while IFS= read -r -d '' path; do
    paths+=("$path"); labels+=("(USB) ${path#"${CHA_ROOT:-}/mnt/"}")
  done < <(find "${CHA_ROOT:-}/mnt" -maxdepth 5 -type f -name neogeo.zip -print0 2>/dev/null)
  while CHA_PICK_PAGED=1 cha_pick "NEO GEO BIOS | Current: $status" "$selected" 'Use BIOS from imported games' "${labels[@]}"; do
    selected=$CHA_PICK
    if ((!selected)); then
      cha_library_transaction cha_library_clear_bios "$id" || cha_library_error 1
      return 0
    fi
    if cha_pick 'USE THIS BIOS FOR EVERY NEO GEO GAME IN THIS LIST?' 0 'Cancel' 'Install Neo Geo BIOS' && ((CHA_PICK==1)); then
      path=${paths[selected-1]}
      if cha_library_transaction cha_library_set_bios "$id" "$path"; then
        cha_message 'Neo Geo BIOS installed for this list.'
      else
        cha_message 'Could not install the BIOS. Check the original neogeo.zip file.'
      fi
      return 0
    fi
  done
}

cha_library_edit_menu() {
  local id=$1 title target key game_row menu_row=0
  local -a keys games actions
  while :; do
    title=$(cha_library_title "$id")
    actions=('Choko Game List Core Manager' 'Import games from USB' 'Add a game from internal storage' 'Manage a game in this list'
      'Choose list default core' 'Duplicate list' 'Rename list' 'Set as default'
      'Merge another internal list' 'Install or replace Neo Geo BIOS')
    if [[ $id != main ]]; then actions+=('Delete list'); fi
    actions+=(Back)
    CHA_PICK_PAGED=1 cha_pick "$title" "$menu_row" "${actions[@]}" || return 0
    menu_row=$CHA_PICK
    case $((menu_row-1)) in
      -1) cha_core_game_matrix_menu internal "$id" <(cha_library_catalogue "$id") "$title";;
      0) cha_library_import_menu "$id";;
      1) cha_library_storage_menu "$id" add;;
      2)
        game_row=0
        while cha_library_choose_rom "$id" "$game_row"; do
          game_row=$CHA_PICK
          cha_library_manage_game "$id" "${keys[game_row]}" "${games[game_row]}"
        done;;
      3) cha_library_core_menu "$id" '' 'LIST DEFAULT CORE';;
      4)
        cha_library_enter_name 'NAME THE DUPLICATE' "${title:0:41} Copy" || continue
        target=$(cha_library_make_id)
        cha_library_transaction cha_library_duplicate "$id" "$target" "$CHA_LIBRARY_NAME" || cha_library_error 1;;
      5)
        cha_library_enter_name 'RENAME GAME LIST' "$title" || continue
        cha_library_transaction cha_library_edit_field L "$id" '' 3 "$CHA_LIBRARY_NAME" || cha_library_error 1;;
      6)
        local key=
        cha_build_lists
        if [[ $id == main ]]; then
          key='""'
        else
          for target in "${!_cha_library_list_ids[@]}"; do
            if [[ ${_cha_library_list_ids[$target]} == "$id" ]]; then key=$target; break; fi
          done
        fi
        if [[ $key && $(cha_library_catalogue "$id") ]]; then
          getMenuOptionId "$key"
          _cha_default_id=$_var_menu_option_id
          if cha_save_settings; then cha_message "$title is the default game list."; else cha_library_error 1; fi
        else
          cha_message 'Add at least one game before setting this list as the default.'
        fi;;
      7) cha_library_merge_menu "$id";;
      8) cha_library_bios_menu "$id";;
      9)
        [[ $id != main ]] || return 0
        cha_pick "DELETE $title?" 0 'Cancel' 'Delete list and keep game files' || continue
        ((CHA_PICK==1)) || continue
        if cha_library_transaction cha_library_delete_list "$id"; then
          cha_message 'List deleted. The game files are still in internal storage.'
          return 0
        fi
        cha_library_error 1;;
      *) return 0;;
    esac
  done
}

cha_library_manager() {
  local row id manager_row=0 delete_row
  local -a ids labels origins external external_labels
  while :; do
    cha_library_choices
    cha_core_external_choices
    CHA_PICK_PAGED=1 cha_pick 'GAME LIST MANAGER' "$manager_row" "${labels[@]}" "${external_labels[@]}" \
      'Create an internal list' 'Delete from internal storage' 'Manage removed USB lists' 'Back' || return 0
    row=$CHA_PICK; manager_row=$row
    if ((row<${#ids[@]})); then
      id=${ids[row]}
      if cha_library_ensure_list "$id" "${origins[row]}"; then cha_library_edit_menu "$id"; else cha_library_error 1; fi
    elif ((row<${#ids[@]}+${#external[@]})); then
      row=$((row-${#ids[@]}))
      if declare -F cha_usb_list_entry >/dev/null && cha_usb_list_entry "${external[row]}"; then
        cha_usb_edit_menu "${external[row]}"
      else
        cha_core_edit_external "${external[row]}" "${external_labels[row]}"
      fi
    else
      case $((row-${#ids[@]}-${#external[@]})) in
        0)
          cha_library_enter_name 'NAME THE NEW LIST' 'New collection' || continue
          id=$(cha_library_make_id)
          if cha_library_transaction cha_library_new_list "$id" "$CHA_LIBRARY_NAME"; then cha_library_edit_menu "$id"
          else cha_library_error 1; fi;;
        1)
          delete_row=0
          while cha_pick 'DELETE FROM INTERNAL STORAGE' "$delete_row" 'Shared game library' 'Older Automatic Lists'; do
            delete_row=$CHA_PICK
            case $delete_row in
              0) cha_library_storage_menu '' delete;;
              1) cha_library_legacy_storage_menu;;
            esac
          done;;
        2) cha_usb_removed_menu;;
        *) return 0;;
      esac
    fi
  done
}

cha_usb_copy_list() {
  local catalogue=${_cha_core_lists[$1]} pack name title id result
  pack=${catalogue%/*}; name=${catalogue##*/}; name=${name%.txt}
  title=$(cha_usb_title "$pack" "$name") || return 0
  id=$(cha_library_make_id)
  printf '\033[H\033[2J\n  Copying %s to internal storage...\n' "$title"
  if cha_library_transaction cha_usb_copy_to_internal "$id" "$pack" "$name"; then
    cha_message "Copied $title. It is now available in Select games list."
  else
    result=$?
    case $result in
      2) cha_message 'There are no visible games to copy.';;
      3) cha_message 'An internal list already has this name. Rename one of the lists and try again.';;
      4) cha_message 'The USB list default core could not be copied. Check its core selection and available storage.';;
      5) cha_message 'This name cannot be used for an internal list. Rename the USB list and try again.';;
      *) cha_message 'Could not copy the list. Check its ROM files, selected cores and available internal storage.';;
    esac
  fi
}

cha_usb_copy_list_picker() {
  local entry catalogue pack name
  local -a external external_labels sources=() titles=()
  cha_core_external_choices
  for entry in "${external[@]}"; do
    cha_usb_list_entry "$entry" || continue
    catalogue=${_cha_core_lists[$entry]}
    pack=${catalogue%/*}; name=${catalogue##*/}; name=${name%.txt}
    sources+=("$entry"); titles+=("$(cha_usb_title "$pack" "$name")")
  done
  if ((${#sources[@]} == 0)); then
    cha_message 'Connect a USB stick with a compatible game list.'
    return 0
  fi
  if CHA_PICK_PAGED=1 cha_pick 'IMPORT GAME LIST FROM USB' 0 "${titles[@]}"; then
    cha_usb_copy_list "${sources[CHA_PICK]}"
  fi
}

cha_usb_edit_menu() {
  local entry=$1 catalogue=${_cha_core_lists[$1]} pack name state title result row=0
  pack=${catalogue%/*}; name=${catalogue##*/}; name=${name%.txt}
  if cha_usb_has_raw_snes "$pack/roms/$name"; then
    cha_list_add_new_roms "$pack" "$name" || cha_message 'Could not update the SNES catalogue. Check that the USB is writable.'
  fi
  state=$(cha_usb_state "$pack" "$name") || return 0
  while :; do
    title="(USB) $(cha_usb_title "$pack" "$name")"
    if [[ -d $state/merge ]]; then
      cha_pick "$title | Merge pending" 0 'Resume merge' || return 0
      if cha_usb_finish_merge "$pack" "$name"; then cha_message 'USB merge completed.'
      else cha_message 'The merge could not finish. Keep the same USB connected and check the destination files.'; fi
      continue
    fi
    cha_pick "$title" "$row" 'Choko Game List Core Manager' 'Manage a game in this list' 'Choose list default core' \
      'Copy list to internal storage' 'Duplicate list' 'Rename list' 'Merge another internal list' \
      'Install or replace Neo Geo BIOS' 'Delete list' || return 0
    row=$CHA_PICK
    case $row in
      0|1)
        if [[ ! -s $catalogue ]]; then cha_message 'Launch this list once to generate its catalogue.'; continue; fi
        if ((row==0)); then
          cha_core_game_matrix_menu external "$entry" <(cha_usb_filter_catalogue "$pack" "$name" "$catalogue") "$title"
        else
          cha_usb_manage_games "$entry" "$pack" "$name"
        fi;;
      2) cha_core_list_default_menu "${_cha_core_files[$entry]}" "${_cha_core_dirs[$entry]}";;
      3) cha_usb_copy_list "$entry";;
      4)
        cha_library_enter_name 'NAME THE DUPLICATE' "${title:6:41} Copy" || continue
        printf '\033[H\033[2J\n  Copying and verifying the USB list...\n'
        if cha_usb_duplicate "$pack" "$name" "$CHA_LIBRARY_NAME"; then
          cha_message 'USB list duplicated.'
        else
          result=$?
          case $result in
            3) cha_message 'That name is already in use on this USB stick.';;
            4) cha_message 'There is not enough free space on the USB stick.';;
            *) cha_message 'Could not duplicate the list. Check that it has a catalogue and the USB is writable.';;
          esac
        fi;;
      5)
        cha_library_enter_name 'RENAME GAME LIST' "${title:6}" || continue
        if ! cha_usb_writable "$pack" "$name" ||
           ! cha_write_core_setting "$state/title" "$CHA_LIBRARY_NAME"; then
          cha_message 'Could not rename the USB list.'
        fi;;
      6) cha_usb_merge_menu "$pack" "$name";;
      7) cha_usb_bios_menu "$pack" "$name";;
      8) cha_usb_delete_menu "$pack" "$name"; cha_usb_list_hidden "$pack" "$name" && return 0;;
    esac
  done
}

cha_usb_manage_games() {
  local entry=$1 pack=$2 name=$3 catalogue=$2/$3.txt key game rom title index core selected=0 state
  local -a keys=() labels=()
  local -A active=()
  state=$(cha_usb_state "$pack" "$name") || return 0
  while :; do
    keys=(); labels=(); active=()
    while IFS=$'\t' read -r rom core; do active[$rom]=$core; done < <(cha_core_read "${_cha_core_files[$entry]}")
    while IFS=$'\t' read -r rom title; do
      core=${active[$rom]:-List default}
      if [[ $core == factory ]]; then core='Built-in factory core'; fi
      keys+=("$rom"); labels+=("${title:0:34} [$core]")
    done < <(cha_core_games <(cha_usb_filter_catalogue "$pack" "$name" "$catalogue"))
    if [[ -d $state/excluded ]]; then labels+=('Restore an excluded game'); fi
    if ((${#labels[@]}==0)); then cha_message 'This list has no visible games.'; return 0; fi
    CHA_PICK_PAGED=1 cha_pick 'SELECT A GAME' "$selected" "${labels[@]}" || return 0
    selected=$CHA_PICK
    if ((selected==${#keys[@]})); then
      cha_usb_restore_game_menu "$pack" "$name" "$state"
      continue
    fi
    key=${keys[selected]}; game=${labels[selected]% \[*}; index=0
    while cha_pick "$game" "$index" 'Choose game core' 'Button profile' 'Choose system badge' 'Choose genre' \
        'Copy to another list' 'Move to another list' 'Remove from this list'; do
      index=$CHA_PICK
      case $index in
        0) cha_core_manage_list "$game" <(awk -v k="$key" '$6==k' "$catalogue") \
            "${_cha_core_files[$entry]}" "${_cha_core_dirs[$entry]}" single;;
        1) cha_library_button_profile_menu usb "$key" "$catalogue";;
        2) CHA_LIBRARY_STATE=$pack/$name.metadata.tsv cha_library_tag_menu usb "$key" system "$catalogue";;
        3) CHA_LIBRARY_STATE=$pack/$name.metadata.tsv cha_library_tag_menu usb "$key" genre "$catalogue";;
        4|5) if cha_usb_transfer_menu "$pack" "$name" "$key" "$index" && ((index==5)); then break; fi;;
        6)
          if cha_pick 'REMOVE THIS GAME FROM THE USB LIST?' 0 'Cancel' 'Remove game and keep its files' && ((CHA_PICK==1)); then
            if cha_usb_exclude_game "$pack" "$name" "$key"; then break; else cha_library_error 1; fi
          fi;;
      esac
    done
  done
}

cha_usb_restore_game_menu() {
  local pack=$1 name=$2 state=$3 path
  local -a games=()
  for path in "$state/excluded/"*; do
    [[ -f $path && ! -L $path ]] && games+=("${path##*/}")
  done
  (("${#games[@]}")) || { cha_message 'There are no excluded games.'; return 0; }
  if CHA_PICK_PAGED=1 cha_pick 'RESTORE AN EXCLUDED GAME' 0 "${games[@]}"; then
    cha_usb_restore_game "$pack" "$name" "${games[CHA_PICK]}" || cha_library_error 1
  fi
}

cha_usb_transfer_menu() {
  local pack=$1 name=$2 key=$3 mode=$4 i=0
  local -a ids labels origins
  cha_library_choices
  while CHA_PICK_PAGED=1 cha_pick 'DESTINATION INTERNAL GAME LIST' "$i" "${labels[@]}"; do
    i=$CHA_PICK
    if cha_library_ensure_list "${ids[i]}" "${origins[i]}" &&
       cha_library_transaction cha_library_import "${ids[i]}" "$pack" "$name" "$key"; then
      if ((mode==5)) && ! cha_usb_exclude_game "$pack" "$name" "$key"; then
        cha_message 'Copied to the internal list. The USB entry could not be removed.'
        return 1
      fi
      cha_message "Saved to ${labels[i]}."
      return 0
    fi
    cha_message 'The game could not be copied to this list. Check the ROM, available space and any duplicate entry.'
  done
  return 1
}

cha_usb_merge_menu() (
  local pack=$1 name=$2 view index=0 count bytes conflicts item key plan
  local -a ids labels origins details
  cha_library_choices
  while CHA_PICK_PAGED=1 cha_pick 'MERGE FROM AN INTERNAL LIST' "$index" "${labels[@]}"; do
    index=$CHA_PICK
    cha_library_ensure_list "${ids[index]}" "${origins[index]}" || { cha_library_error 1; continue; }
    view=$(mktemp -d "${CHA_ROOT:-}/run/cha-usb-view.XXXXXX") || return 1
    trap 'rm -rf -- "$view"' EXIT
    mkdir -- "$view/base" || return 1
    ln -s -- "${CHA_ROOT:-}/usr/share/roms" "$view/base/roms" || return 1
    for item in games sounds options; do
      ln -s -- "${CHA_ROOT:-}/opt/capcom/assets/$item" "$view/base/$item" || return 1
    done
    if ! cha_library_view "${ids[index]}" "$view" || ! cha_usb_merge_plan "$pack" "$name" "$view"; then
      cha_message 'Could not prepare the merge. Check the source list and files.'
      rm -rf -- "$view"; continue
    fi
    count=$(wc -l < "$view/merge/included"); bytes=$(cat "$view/merge/bytes")
    mapfile -t details < "$view/merge/conflicts"
    local -a choices=('Cancel' 'Merge and keep existing USB files')
    if ((${#details[@]})); then choices+=('Review differing files'); fi
    while cha_pick "MERGE TO USB | $count games, $(((bytes+1023)/1024)) KiB, ${#details[@]} conflicts" 0 "${choices[@]}"; do
      case $CHA_PICK in
        0) break;;
        2) CHA_PICK_PAGED=1 cha_pick 'FILES THAT WILL KEEP THEIR USB VERSION' 0 "${details[@]}" || :;;
        1)
          if ((count==0)); then cha_message 'There are no new games to merge.'; return 0; fi
          printf '\033[H\033[2J\n  Copying and verifying game files...\n'
          local result
          if cha_usb_prepare_merge "$pack" "$name" "$view"; then
            if cha_usb_finish_merge "$pack" "$name"; then cha_message 'USB list merged.'
            else cha_message 'The merge is pending. Reopen this list to resume.'; fi
          else
            result=$?
            if ((result==4)); then cha_message 'There is not enough free space on the USB stick.'
            else cha_message 'No merge was published. Check the USB stick and retry.'; fi
          fi
          return 0;;
      esac
    done
    rm -rf -- "$view"
  done
)

cha_usb_bios_menu() {
  local pack=$1 name=$2 target=$1/roms/$2/neogeo.zip path selected=0
  local -a files=() labels=()
  while IFS= read -r -d '' path; do
    [[ $path != "$target" ]] || continue
    files+=("$path"); labels+=("(USB) ${path#"${CHA_ROOT:-}/mnt/"}")
  done < <(find "${CHA_ROOT:-}/mnt" -maxdepth 5 -type f -iname neogeo.zip -print0)
  (("${#files[@]}")) || { cha_message 'No other Neo Geo BIOS archive was found on USB.'; return 0; }
  while CHA_PICK_PAGED=1 cha_pick 'CHOOSE A NEO GEO BIOS' "$selected" "${labels[@]}"; do
    selected=$CHA_PICK; path=${files[selected]}
    if cha_pick 'USE THIS BIOS FOR THE USB LIST?' 0 'Cancel' 'Install Neo Geo BIOS' && ((CHA_PICK==1)); then
      if cha_usb_writable "$pack" "$name" && cha_usb_path "$pack" "$target" &&
         cha_usb_room "$pack" "$(cha_usb_file_size "$path")" && cha_usb_copy_verified "$path" "$target"; then
        cha_message 'Neo Geo BIOS installed.'
      else cha_message 'Could not install the BIOS on the USB stick.'; fi
      return 0
    fi
  done
}

cha_usb_cleanup_menu() {
  local pack=$1 name=$2 state catalogue plan path bytes total=0
  local -a details=()
  state=$(cha_usb_state "$pack" "$name") || return 0
  catalogue=$pack/$name.txt
  if [[ -f $state/catalogue.txt ]]; then catalogue=$state/catalogue.txt; fi
  plan=$(cha_usb_cleanup_plan "$pack" "$name" "$catalogue") || { cha_message 'Could not read the list for cleanup.'; return 0; }
  while IFS=$'\t' read -r _ bytes path; do
    [[ $path ]] || continue
    total=$((total+bytes)); details+=("$path")
  done <<< "$plan"
  local -a choices=('Cancel' 'Confirm removal')
  if ((${#details[@]})); then choices+=('Preview files'); fi
  while cha_pick "REMOVE USB LIST | ${#details[@]} files, $(((total+1023)/1024)) KiB" 0 "${choices[@]}"; do
    case $CHA_PICK in
      0) return 0;;
      1)
        if cha_usb_clean_list "$pack" "$name" "$plan"; then cha_message 'List and verified unused files removed.'
        else cha_message 'Cleanup did not finish. Review the remaining files in Manage removed USB lists.'; fi
        return 0;;
      2) CHA_PICK_PAGED=1 cha_pick 'FILES TO REMOVE FROM USB' 0 "${details[@]}" || :;;
    esac
  done
}

cha_usb_delete_menu() {
  local pack=$1 name=$2
  while cha_pick 'DELETE USB GAME LIST' 0 'Remove list only' 'Remove list and unused files'; do
    if ((CHA_PICK==0)); then
      if cha_pick 'HIDE THIS LIST AND KEEP ITS FILES?' 0 'Cancel' 'Remove list only' && ((CHA_PICK==1)); then
        cha_usb_hide_list "$pack" "$name" || cha_message 'Could not remove the USB list.'
        return 0
      fi
    else
      cha_usb_cleanup_menu "$pack" "$name"
      cha_usb_list_hidden "$pack" "$name" && return 0
    fi
  done
}

cha_usb_removed_menu() {
  local pack state removed name item row
  local -a packs names labels actions
  cha_build_lists
  while :; do
    packs=(); names=(); labels=()
    for pack in "${CHA_ROOT:-}/mnt/"*; do
      cha_usb_pack "$pack" || continue
      for removed in "$pack/.cha-usb-lists/"*/removed; do
        [[ -f $removed && ! -L $removed ]] && IFS= read -r name < "$removed" || continue
        state=$(cha_usb_state "$pack" "$name") || continue
        [[ $removed == "$state/removed" ]] || continue
        packs+=("$pack"); names+=("$name"); labels+=("(USB) $(cha_usb_title "$pack" "$name")")
      done
    done
    (("${#labels[@]}")) || { cha_message 'There are no removed lists on the USB stick.'; return 0; }
    CHA_PICK_PAGED=1 cha_pick 'REMOVED USB GAME LISTS' 0 "${labels[@]}" || return 0
    item=$CHA_PICK; pack=${packs[item]}; name=${names[item]}; state=$(cha_usb_state "$pack" "$name")
    actions=('Review or clean up unused files')
    if [[ ! -f $state/cleanup ]]; then actions=('Restore list' "${actions[@]}"); fi
    while cha_pick "${labels[item]}" 0 "${actions[@]}"; do
      case ${actions[CHA_PICK]} in
        'Restore list')
          if cha_usb_restore_list "$pack" "$name"; then cha_message 'USB list restored.'; break
          else cha_message 'Could not restore the USB list. Check that it still has a catalogue.'; fi;;
        *) cha_usb_cleanup_menu "$pack" "$name"; break;;
      esac
    done
  done
}
