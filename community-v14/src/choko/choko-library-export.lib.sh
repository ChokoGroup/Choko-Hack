# Export through the same resolved views used by the carousel. Keep each list
# in a separate pack so that two lists can use different files with the same name.
cha_export_error() {
  printf 'Error: %s\n' "$*" >&2
  return 1
}

cha_library_export_core() {
  local value=$1 path=${2:-} leaf
  case $value in
    factory) printf '%s\n' factory; return 0;;
    -|device)
      if [[ ! -s ${CHA_ROOT:-}/.choko/core-overrides/device-default ]]; then
        printf '%s\n' factory; return 0
      fi
      path=$(cha_device_core_path) || { cha_export_error 'The device default core is unavailable.'; return 1; };;
    *)
      [[ $path ]] || path=$(cha_core_resolve "$(cha_core_device_dir)" "$value") ||
        { cha_export_error "Core unavailable: $value"; return 1; };;
  esac
  leaf=${path##*/}
  cha_core_filename "$leaf" || { cha_export_error "Unsupported core filename: $leaf"; return 1; }
  cha_export_file "$path" "patches/$leaf" || return $?
  printf 'usb:%s\n' "$leaf"
}

# These functions run only inside cha_library_export_pack.
cha_export_file() {
  local source=$1 target=$pack/$2 resolved size
  [[ -f $source ]] || { cha_export_error "Missing source for $2"; return 1; }
  resolved=$(readlink -f -- "$source") || { cha_export_error "Cannot resolve source for $2"; return 1; }
  case "$resolved" in
    "$root"/usr/share/roms/*|"$root"/opt/capcom/assets/*|"$root"/opt/capcom/cha-usb-export-launcher.sh|"$root"/.choko/*|"$work"/*) ;;
    *) cha_export_error "Unexpected source for $2"; return 1;;
  esac
  cha_usb_path "$pack" "$target" || { cha_export_error "Invalid destination for $2"; return 1; }
  if [[ -e $target ]]; then
    cmp -s -- "$source" "$target" || cha_export_error "Conflicting copies of $2"
    return $?
  fi
  size=$(cha_usb_file_size "$source") || { cha_export_error "Cannot read size of $2"; return 1; }
  cha_usb_room "$pack" "$size" || { cha_export_error "Not enough free USB space for $2"; return 4; }
  mkdir -p -- "${target%/*}" && cp -- "$source" "$target" && cmp -s -- "$source" "$target" ||
    cha_export_error "Could not copy or verify $2"
}

cha_library_export_pack() (
  local id=$1 origin=$2 name=$3 pack=$4 work=$5 root=${CHA_ROOT:-}
  local view=$work/view state key art music source leaf path core profile system genre year flags label
  local default legacy_core= options selected
  local -A games=()
  local CHA_LIBRARY_STATE=$work/catalogue.tsv
  [[ -s $root/opt/capcom/cha-usb-export-launcher.sh ]] ||
    { cha_export_error 'The export launcher is missing. Reapply the USB export update.'; return 1; }
  if [[ -f $CHA_LIBRARY/catalogue.tsv ]]; then
    [[ ! -L $CHA_LIBRARY/catalogue.tsv ]] && cp -- "$CHA_LIBRARY/catalogue.tsv" "$CHA_LIBRARY_STATE" || return 1
  else
    : > "$CHA_LIBRARY_STATE" || return 1
  fi
  if [[ ! $(cha_library_title "$id") ]]; then
    if [[ $id == main ]]; then
      cha_library_capture_main || return 1
    else
      legacy_core=$(cha_library_legacy_core "$origin") || return 1
      selected=$legacy_core
      case $legacy_core in factory|-) legacy_core=;; *) selected=${legacy_core##*/};; esac
      cha_library_capture "$id" "$name" "legacy:$origin" "$root/.choko/$origin.txt" \
        "$root/.choko/$origin.cores.tsv" "$selected" || return 1
    fi
  fi
  mkdir -p -- "$view/base" "$pack/roms/$name" "$pack/patches" \
    "$pack/assets/"{games,options/large,sounds/music/set2} || return 1
  ln -s -- "$root/usr/share/roms" "$view/base/roms" || return 1
  for path in games sounds options; do
    ln -s -- "$root/opt/capcom/assets/$path" "$view/base/$path" || return 1
  done
  if [[ $(cha_library_rows E "$id") ]]; then
    cha_library_view "$id" "$view" || { cha_export_error 'Could not build the list view. Check its ROMs and BIOS in Game list manager.'; return 1; }
  else
    : > "$view/games.txt" && : > "$view/cores.tsv" && : > "$view/metadata.tsv" || return 1
  fi
  state=$(cha_usb_state "$pack" "$name") || return 1
  mkdir -p -- "$state/excluded" || return 1
  printf '%s\n' "$name" > "$state/title" || return 1
  while read -r profile system genre year art key music flags label; do
    [[ $label ]] && cha_core_key "$key" || return 1
    leaf=$key
    if [[ $key =~ ^md_[a-z0-9_]+$ ]]; then leaf=${key#md_}.zip
    else cha_game_archive_key "$key" || return 1; fi
    [[ ! ${games[${leaf,,}]:-} ]] || return 1
    games[${leaf,,}]=1
    cha_export_file "$view/roms/$leaf" "roms/$name/$leaf" || return $?
    for path in "games/$art" "sounds/$music" "sounds/music/set2/$music" \
      "options/${key%.*}.png" "options/large/${key%.*}.png" \
      "options/$key.png" "options/large/$key.png"; do
      [[ ${path##*/} =~ ^[a-zA-Z0-9_.+-]+$ && ${path##*/} != . && ${path##*/} != .. ]] || return 1
      source=$view/$path
      if [[ -e $source || -L $source ]]; then
        cha_export_file "$source" "assets/$path" || return $?
      fi
    done
  done < "$view/games.txt"
  # Keep the support archives but exclude them from automatic catalogue discovery.
  for source in "$view/roms/"*.zip; do
    [[ -f $source ]] || continue
    leaf=${source##*/}
    [[ ! ${games[${leaf,,}]:-} ]] || continue
    if [[ $leaf != neogeo.zip && $(readlink -- "$source") == "$view/base/roms/"* ]]; then continue; fi
    cha_core_key "$leaf" && cha_export_file "$source" "roms/$name/$leaf" || return $?
    printf '%s\n' "$leaf" >> "$pack/$name.support-roms.txt" || return 1
  done
  default=$(cha_library_rows L "$id" | cut -f4)
  core=$(cha_library_export_core "$default" "$legacy_core") || return $?
  printf '%s\n' "$core" > "$pack/$name.default-core" || return 1
  while IFS=$'\t' read -r key core; do
    cha_core_key "$key" || return 1
    core=$(cha_library_export_core "$core") || return $?
    printf '%s\t%s\n' "$key" "$core" || return 1
  done < "$view/cores.tsv" > "$pack/$name.cores.tsv"
  cha_library_rows O "$id" | cut -f4-6 > "$pack/$name.core-options.tsv" || return 1
  awk -F '\t' 'BEGIN {OFS=FS} {print "M","usb","usb",$1,$2,$3}' \
    "$view/metadata.tsv" > "$pack/$name.metadata.tsv" || return 1
  cp -- "$view/games.txt" "$pack/$name.txt" &&
    cha_export_file "$root/opt/capcom/cha-usb-export-launcher.sh" usb_exec.sh
)

cha_library_export_unassigned() (
  local pack=$1 work=$2 root=${CHA_ROOT:-} field type hash
  [[ -f $CHA_LIBRARY_STATE && ! -L $CHA_LIBRARY_STATE ]] || return 0
  LC_ALL=C awk -F '\t' '
    $1=="E" {used[$3]=1}
    $1=="G" || $1=="T" || $1=="X" || $1=="D" {rows[NR]=$0}
    END {
      for (i=1;i<=NR;i++) {
        split(rows[i],row,FS)
        if (row[1]=="X" && !used[row[5]]) origins[row[2]]=1
      }
      for (i=1;i<=NR;i++) {
        split(rows[i],row,FS)
        if (((row[1]=="G" || row[1]=="T") && !used[row[2]]) ||
            (row[1]=="X" && !used[row[5]]) || (row[1]=="D" && origins[row[2]])) print rows[i]
      }
    }' "$CHA_LIBRARY_STATE" > "$work/unassigned.tsv" || return 1
  [[ -s $work/unassigned.tsv ]] || return 0
  mkdir -- "$pack" || return 1
  while IFS=$'\t' read -r type hash; do
    cha_export_file "$CHA_LIBRARY/$type/$hash" "$type/$hash" || return $?
  done < <(awk -F '\t' '
    function out(kind,hash) {if (length(hash)==64 && hash!~/[^a-f0-9]/ && !seen[kind FS hash]++) print kind FS hash}
    $1=="G" {out("roms",$4); out("roms",$5); for (i=6;i<=9;i++) out("media",$i)}
    $1=="T" {out("media",$3)}
    $1=="D" {out("roms",$4)}
  ' "$work/unassigned.tsv")
  cha_export_file "$work/unassigned.tsv" catalogue.tsv &&
    printf '%s\n' 'Games retained in internal shared storage without a list. The catalogue maps their filenames and media to the SHA256-named files.' \
      'This folder is an archive of the unassigned files.' > "$pack/README.txt"
)

cha_library_export_usb() (
  local destination=$1 mode=$2 index=$3 root=${CHA_ROOT:-} work stage prefix final name i used count=0
  local -a ids labels origins
  local -A names=()
  names['unassigned library files']=1
  [[ $destination == "$root/mnt" && $destination == "$(readlink -f -- "$destination")" ]] || return 1
  cha_library_choices
  [[ $mode == all || $index =~ ^[0-9]+$ ]] || return 1
  work=$(mktemp -d "$root/run/cha-library-export.XXXXXX") || return 1
  stage=$(mktemp -d "$destination/.cha-export-incomplete.XXXXXX") ||
    { rmdir -- "$work"; cha_export_error 'Could not create a folder on the USB drive.'; return 1; }
  trap 'rm -rf -- "$work" "$stage"' EXIT
  prefix="CHA Export $(date +%Y-%m-%d-%H%M%S) ${stage##*.}"
  final=$destination/$prefix
  for i in "${!ids[@]}"; do
    [[ $mode == all || $index == "$i" ]] || continue
    name=${labels[i]}
    # Windows reserves punctuation, trailing dots and names such as CON.
    if ! cha_library_name "$name" || [[ $name == *. || $name == *' ' ||
      ${name%%.*} =~ ^([Cc][Oo][Nn]|[Pp][Rr][Nn]|[Aa][Uu][Xx]|[Nn][Uu][Ll]|[Cc][Oo][Mm][1-9]|[Ll][Pp][Tt][1-9])$ ||
      $name == games[12][A-F] ]]; then name="List ${ids[i]}"; fi
    used=${name,,}
    if [[ ${names[$used]:-} ]]; then name="List ${ids[i]}"; fi
    names[${name,,}]=1
    printf '  Exporting %s…\n' "${labels[i]}" >&2
    mkdir -- "$work/$i" || return 1
    if [[ $mode == all ]]; then
      cha_library_export_pack "${ids[i]}" "${origins[i]}" "$name" "$stage/$name" "$work/$i" || return $?
    else
      cha_library_export_pack "${ids[i]}" "${origins[i]}" "$name" "$stage" "$work/$i" || return $?
    fi
    rm -rf -- "$work/$i" || return 1
    count=$((count+1))
  done
  ((count)) || return 1
  if [[ $mode == all ]]; then
    cha_library_export_unassigned "$stage/Unassigned library files" "$work" || return $?
    printf '%s\n' 'Each subfolder is a Choko USB pack. Copy a pack folder to the root of the USB drive to use it on the CHA.' \
      'Use Import game list from USB in the Helper to restore a pack to internal storage.' > "$stage/README.txt" || return 1
  fi
  [[ ! -e $final ]] && sync && mv -- "$stage" "$final" && sync ||
    { cha_export_error 'Could not finish and publish the USB export.'; return 1; }
  printf '%s\n' "$prefix"
)

cha_library_export_menu() {
  local destination="${CHA_ROOT:-}/mnt" source disk mode index=0 result row=0 usb=0 trace report detail
  local -a ids labels origins
  cha_build_lists
  source=$(awk -v point="$destination" '$2==point {print $1;exit}' "${CHA_ROOT:-}/proc/mounts")
  while IFS= read -r disk; do
    case $source in "/dev/$disk"|"/dev/$disk"[1-9]*) usb=1; break;; esac
  done < <(cha_usb_list_disks)
  if ((!usb)); then cha_message 'Connect a writable USB drive to export games.'; return 0; fi
  while cha_pick 'EXPORT GAMES TO USB' "$row" 'Export one internal list' 'Export all internal lists' 'Back'; do
    row=$CHA_PICK
    case $row in
      0)
        cha_library_choices
        CHA_PICK_PAGED=1 cha_pick 'CHOOSE AN INTERNAL LIST' 0 "${labels[@]}" 'Back' || continue
        index=$CHA_PICK
        ((index<${#ids[@]})) || continue
        mode=one;;
      1) mode=all;;
      *) return 0;;
    esac
    cha_pick 'CREATE A NEW EXPORT FOLDER ON USB?' 0 'Cancel' 'Export' || continue
    ((CHA_PICK==1)) || continue
    printf '\033[H\033[2J\n  Copying and verifying files. Leave the USB drive connected.\n'
    trace=$(mktemp "${CHA_ROOT:-}/run/cha-export-report.XXXXXX") ||
      { cha_message 'Could not open the export report.'; continue; }
    if result=$(cha_library_export_usb "$destination" "$mode" "$index" 2>"$trace"); then
      cha_message "Export verified: $result"
    else
      detail=$(awk '/^Error:/ {msg=$0} END {print substr(msg,8,100)}' "$trace")
      report=$(mktemp "$destination/CHA-Export-Report.XXXXXX") || report=
      if [[ $report ]] && cp -- "$trace" "$report" && mv -- "$report" "$report.txt" && sync; then
        cha_message "${detail:-Export could not finish.}"$'\n  '"Report on USB: ${report##*/}.txt"
      else
        cha_message "${detail:-Export could not finish. Could not save a report on USB.}"
      fi
    fi
    rm -f -- "$trace"
  done
}
