# Managed collections keep membership and core choices in a single atomic catalogue.
cha_library_init() {
  # Use the running system's filesystem. The library is local to each boot image.
  CHA_LIBRARY=${CHA_ROOT:-}/.choko/game-library
  CHA_LIBRARY_STATE=$CHA_LIBRARY/catalogue.tsv
}

cha_library_rows() {
  local type=$1 id=${2:-}
  [[ -f $CHA_LIBRARY_STATE && ! -L $CHA_LIBRARY_STATE ]] || return 0
  awk -F '\t' -v t="$type" -v id="$id" '$1==t && (id=="" || $2==id)' "$CHA_LIBRARY_STATE"
}

cha_library_transaction() (
  umask 077
  mkdir -p -- "$CHA_LIBRARY/roms" "$CHA_LIBRARY/media" "$CHA_LIBRARY/backups" || exit 1
  # The kernel releases the lock after a failed or interrupted import.
  exec 9>"$CHA_LIBRARY/lock" || exit 1
  if command -v flock >/dev/null 2>&1; then
    flock -x 9 || exit 1
  else
    "${CHA_ROOT:-}/.choko/busybox" flock -x 9 || exit 1
  fi
  local change
  change=$(mktemp "$CHA_LIBRARY/catalogue.XXXXXX") || exit 1
  trap 'rm -f -- "$change"' EXIT
  local previous=$CHA_LIBRARY_STATE
  if [[ ! -f $previous ]]; then previous=/dev/null; fi
  cp -- "$previous" "$change" || exit 1
  CHA_LIBRARY_STATE=$change
  "$@" || exit $?
  sync && mv -f -- "$change" "$CHA_LIBRARY/catalogue.tsv" && sync || exit 1
  CHA_LIBRARY_STATE=$CHA_LIBRARY/catalogue.tsv
  if [[ ${cha_library_deleted:-} ]]; then cha_library_prune_deleted "$cha_library_deleted"; fi
  if [[ ${cha_library_legacy_file:-} ]]; then cha_library_finish_legacy_delete; fi
  if [[ ${cha_library_release_set:-} ]]; then cha_library_finish_release; fi
)

cha_library_row() {
  local id=$1 key=$2
  cha_library_rows E "$id" | awk -F '\t' -v key="$key" '$4==key {print; exit}'
}

cha_library_title() {
  cha_library_rows L "$1" | awk -F '\t' '$5!="deleted" {print $3}'
}

cha_library_list_deleted() {
  [[ $(cha_library_rows L "$1" | cut -f5) == deleted ]]
}

cha_library_delete_list() {
  local id=$1
  [[ $id != main && $(cha_library_title "$id") ]] || return 1
  cha_library_remove_entries "$id" '' &&
    cha_library_clear_bios "$id" &&
    cha_library_edit_field L "$id" '' 5 deleted
}

cha_library_id() {
  [[ $1 =~ ^[a-f0-9]{20}$ || $1 = main ]]
}

cha_library_name() {
  local valid='^[a-zA-Z0-9][a-zA-Z0-9_. ()-]{0,55}$'
  [[ $1 =~ $valid ]]
}

cha_library_new_list() {
  local id=$1 name=$2 core=${3:--}
  cha_library_id "$id" && cha_library_name "$name" || return 1
  [[ ! $(cha_library_rows L "$id") ]] || return 1
  printf 'L\t%s\t%s\t%s\n' "$id" "$name" "$core" >> "$CHA_LIBRARY_STATE"
}

cha_library_write_entries() {
  local id=$1 list=$2 source=$3 overrides=$4 key row core
  local -A route=() seen=()
  awk 'NF>=9 && $1 !~ /^#/ && $6 !~ /^[a-zA-Z0-9_.-]+[.]zip$/ {exit 1}' "$list" || return 1
  while IFS=$'\t' read -r key core; do route[$key]=$core; done < <(cha_core_read "$overrides")
  while IFS=$'\t' read -r key row; do
    [[ ! ${seen[$key]:-} ]] || continue
    seen[$key]=1
    printf 'E\t%s\t%s\t%s\t%s\t%s\n' "$id" "$source" "$key" "${route[$key]:--}" "$row"
  done < <(awk 'NF>=9 && $1 !~ /^#/ && $6 ~ /^[a-zA-Z0-9_.-]+[.]zip$/ {gsub(/[[:cntrl:]]/, " "); print $6 "\t" $0}' "$list") >> "$CHA_LIBRARY_STATE"
}

cha_library_capture() {
  local id=$1 name=$2 source=$3 catalogue=$4 cores=$5 default=${6:--}
  [[ ! $(cha_library_title "$id") ]] || return 0
  [[ -s $catalogue ]] || return 1
  cha_library_new_list "$id" "$name" "$default" &&
    cha_library_write_entries "$id" "$catalogue" "$source" "$cores"
}

cha_library_capture_main() {
  cha_library_capture main "$(cha_core_main_title)" stock "${CHA_ROOT:-}/opt/capcom/assets/games.txt" \
    "${CHA_ROOT:-}$CHA_MAIN_CORE_FILE"
}

cha_library_duplicate() {
  local source=$1 target=$2 name=$3 core rows
  core=$(cha_library_rows L "$source" | cut -f4)
  [[ $core ]] && cha_library_new_list "$target" "$name" "$core" || return 1
  rows=$(awk -F '\t' -v from="$source" -v id="$target" '
    BEGIN {OFS=FS} $2==from && ($1=="E" || $1=="M" || $1=="O" || $1=="B") {$2=id; print}
  ' "$CHA_LIBRARY_STATE") || return 1
  [[ ! $rows ]] || printf '%s\n' "$rows" >> "$CHA_LIBRARY_STATE"
}

cha_library_merge_plan() {
  local source=$1 target=$2
  awk -F '\t' -v s="$source" -v t="$target" '
    $1=="E" && $2==s {order[++n]=$4; ref[$4]=$3; core[$4]=$5}
    $1=="E" && $2==t {have[$4]=$3}
    END {
      for (i=1;i<=n;i++) {
        k=order[i]
        status=!(k in have) ? "new" : (have[k]==ref[k] ? "existing" : "conflict")
        printf "%s\t%s\t%s\t%s\t%s\n",status,k,core[k],ref[k],have[k]
      }
    }' "$CHA_LIBRARY_STATE"
}

cha_library_merge() {
  local source=$1 target=$2 mode=$3 expected=$4 plan temporary
  [[ $source != "$target" && $(cha_library_title "$source") && $(cha_library_title "$target") ]] || return 1
  [[ $mode == keep || $mode == source ]] || return 1
  plan=$(cha_library_merge_plan "$source" "$target") || return 1
  [[ $plan && $plan == "$expected" ]] || return 3
  temporary=$(mktemp "$CHA_LIBRARY/merge.XXXXXX") || return 1
  if awk -F '\t' -v s="$source" -v t="$target" -v mode="$mode" '
    BEGIN {OFS=FS}
    {lines[NR]=$0}
    $1=="E" && $2==s {source[$4]=$0}
    $1=="E" && $2==t {target[$4]=1}
    END {
      for (i=1;i<=NR;i++) {
        split(lines[i],f,FS)
        if (mode=="source" && f[2]==t && (f[1]=="E" || f[1]=="M" || f[1]=="O") && f[4] in source) {
          if (f[1]=="E") {$0=source[f[4]]; $2=t; print}
          continue
        }
        print lines[i]
      }
      for (i=1;i<=NR;i++) {
        $0=lines[i]
        if ($2==s && (($1=="E" && !($4 in target)) ||
            (($1=="M" || $1=="O") && (mode=="source" || !($4 in target))))) {
          $2=t
          print
        }
      }
    }' "$CHA_LIBRARY_STATE" > "$temporary" && mv -f -- "$temporary" "$CHA_LIBRARY_STATE"; then
    cha_library_check_bios "$target"
    return $?
  fi
  rm -f -- "$temporary"
  return 1
}

cha_library_clear_bios() {
  local id=$1
  awk -F '\t' -v id="$id" '$1!="B" || $2!=id' "$CHA_LIBRARY_STATE" > "$CHA_LIBRARY_STATE.bios" &&
    mv -f -- "$CHA_LIBRARY_STATE.bios" "$CHA_LIBRARY_STATE"
}

cha_library_set_bios() {
  local id=$1 file=$2 hash
  [[ $(cha_library_title "$id") && ${file##*/} == neogeo.zip && -s $file ]] || return 1
  local unzip
  unzip=$(command -v unzip) || return 1
  "$unzip" -p "$file" >/dev/null 2>&1 || return 1
  hash=$(cha_library_publish "$file" "$CHA_LIBRARY/roms") || return 1
  cha_library_clear_bios "$id" &&
    printf 'B\t%s\t%s\n' "$id" "$hash" >> "$CHA_LIBRARY_STATE"
}

cha_library_bios_override() {
  local hash
  hash=$(cha_library_rows B "$1" | cut -f3)
  [[ $hash =~ ^[a-f0-9]{64}$ && -s $CHA_LIBRARY/roms/$hash ]] || return 1
  printf '%s\n' "$CHA_LIBRARY/roms/$hash"
}

cha_library_check_bios() {
  local id=$1 ref candidate active= legacy
  if [[ $(cha_library_rows B "$id") ]]; then cha_library_bios_override "$id" >/dev/null; return $?; fi
  while IFS=$'\t' read -r _ _ ref _; do
    case $ref in
      stock) continue;;
      legacy:*)
        legacy=${ref#legacy:}
        candidate=${CHA_ROOT:-}/usr/share/roms/$legacy/neogeo.zip
        [[ -s $candidate ]] || continue;;
      *)
        candidate=$(cha_library_rows G "$ref" | cut -f5)
        [[ $candidate =~ ^[a-f0-9]{64}$ ]] || continue
        candidate=$CHA_LIBRARY/roms/$candidate;;
    esac
    [[ ! $active || $candidate == "$active" ]] || cmp -s -- "$active" "$candidate" || return 4
    active=$candidate
  done < <(cha_library_rows E "$id")
  return 0
}

cha_library_edit_field() {
  local type=$1 id=$2 key=$3 field=$4 value=$5 temp
  temp=$(mktemp "$CHA_LIBRARY/field.XXXXXX") || return 1
  if awk -F '\t' -v t="$type" -v id="$id" -v k="$key" -v f="$field" -v v="$value" '
    BEGIN {OFS=FS} $1==t && $2==id && (k=="" || $4==k) {$f=v} {print}
  ' "$CHA_LIBRARY_STATE" > "$temp" && mv -f -- "$temp" "$CHA_LIBRARY_STATE"; then return 0; fi
  rm -f -- "$temp"
  return 1
}

cha_library_remove_entries() {
  local id=$1 key=$2 ref=${3:-} temp
  temp=$(mktemp "$CHA_LIBRARY/remove.XXXXXX") || return 1
  if awk -F '\t' -v id="$id" -v k="$key" -v ref="$ref" '
    ($1=="E" || $1=="M" || $1=="O") && ((ref!="" && $3==ref) || (ref=="" && $2==id && (k=="" || $4==k))) {next}
    ($1=="G" || $1=="T") && ref!="" && $2==ref {next} {print}
  ' "$CHA_LIBRARY_STATE" > "$temp" && mv -f -- "$temp" "$CHA_LIBRARY_STATE"; then return 0; fi
  rm -f -- "$temp"
  return 1
}

cha_library_transfer() {
  local from=$1 to=$2 key=$3 operation=$4 record existing source_core target_core
  [[ $from != "$to" && $(cha_library_title "$to") ]] || return 1
  record=$(cha_library_row "$from" "$key")
  [[ $record ]] || return 1
  existing=$(cha_library_row "$to" "$key")
  if [[ $existing ]]; then
    [[ $(cut -f3 <<< "$record") == "$(cut -f3 <<< "$existing")" ]] || return 3
  else
    source_core=$(cha_library_rows L "$from" | cut -f4)
    target_core=$(cha_library_rows L "$to" | cut -f4)
    awk -F '\t' -v id="$to" -v from="$source_core" -v to="$target_core" '
      BEGIN {OFS=FS} {$2=id; if ($5=="-" && from!=to) $5=from; print}
    ' <<< "$record" >> "$CHA_LIBRARY_STATE" || return 1
    local tag
    tag=$(awk -F '\t' -v from="$from" -v k="$key" -v id="$to" '
      BEGIN {OFS=FS} ($1=="M" || $1=="O") && $2==from && $4==k {$2=id; print}
    ' "$CHA_LIBRARY_STATE")
    if [[ $tag ]]; then printf '%s\n' "$tag" >> "$CHA_LIBRARY_STATE" || return 1; fi
  fi
  if [[ $operation == move ]]; then cha_library_remove_entries "$from" "$key"; fi
}

cha_library_replace() {
  local id=$1 key=$2 expected=$3
  shift 3
  [[ $expected && $(cha_library_row "$id" "$key") == "$expected" ]] || return 3
  cha_library_remove_entries "$id" "$key" && "$@"
}

cha_library_publish() (
  local source=$1 directory=$2 method=${3:-copy} digest temp
  [[ -f $source && ! -L $source ]] || exit 1
  digest=$(sha256sum -- "$source") || exit 1
  digest=${digest%% *}
  if [[ -f $directory/$digest ]]; then
    [[ $source -ef $directory/$digest ]] || cmp -s -- "$source" "$directory/$digest" || exit 1
  elif [[ $method != link ]] || ! ln -- "$source" "$directory/$digest" 2>/dev/null; then
    temp=$(mktemp "$directory/.copy.XXXXXX") || exit 1
    trap 'rm -f -- "$temp"' EXIT
    cp -- "$source" "$temp" && cmp -s -- "$source" "$temp" &&
      mv -f -- "$temp" "$directory/$digest" || exit 1
  fi
  printf '%s\n' "$digest"
)

cha_library_store_game() {
  local identity=$1 key=$2 rom=$3 pack=$4 row=$5 method=${6:-copy}
  local rom_hash rom_dir=${rom%/*} bios=- art music small large value alternate track
  local -a media=()
  if [[ $(cha_library_rows G "$identity") ]]; then return 0; fi
  rom_hash=$(cha_library_publish "$rom" "$CHA_LIBRARY/roms" "$method") || return 1
  if ! cha_snes_rom_key "$key" && [[ -s $rom_dir/neogeo.zip ]]; then
    bios=$(cha_library_publish "$rom_dir/neogeo.zip" "$CHA_LIBRARY/roms" "$method") || return 1
  fi
  read -r _ _ _ _ art _ music _ _ <<< "$row"
  small=assets/options/${key%.*}.png large=assets/options/large/${key%.*}.png
  alternate=assets/sounds/music/set2/$music
  music=assets/sounds/$music
  if [[ ! -s $pack/$music && -s $pack/$alternate ]]; then music=$alternate; fi
  for value in "assets/games/$art" "$music" "$small" "$large"; do
    if [[ $value =~ ^assets/([a-zA-Z0-9_-]+/)*[a-zA-Z0-9_.+-]+$ &&
          /$value/ != *'/../'* && -s $pack/$value ]]; then
      value=$(cha_library_publish "$pack/$value" "$CHA_LIBRARY/media" "$method") || return 1
    else
      value=-
    fi
    media+=("$value")
  done
  printf 'G\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$identity" "$key" "$rom_hash" "$bios" "${media[@]}" "$row" >> "$CHA_LIBRARY_STATE" || return 1
  if [[ $alternate != "$music" && $alternate =~ ^assets/sounds/music/set2/[a-zA-Z0-9_.+-]+$ &&
        -s $pack/$alternate ]] && ! cmp -s -- "$pack/$music" "$pack/$alternate"; then
    track=$(cha_library_publish "$pack/$alternate" "$CHA_LIBRARY/media" "$method") || return 1
    printf 'T\t%s\t%s\n' "$identity" "$track" >> "$CHA_LIBRARY_STATE" || return 1
  fi
}

# Separate catalogue variants can share the same ROM bytes and use different media.
cha_library_copy_identity() (
  local key=$1 rom=$2 rom_hash=$3 pack=$4 row=$5 art music path hash
  local stem=${key%.*}
  read -r _ _ _ _ art _ music _ _ <<< "$row"
  local -a hashes=()
  for path in "${rom%/*}/neogeo.zip" "$pack/assets/games/$art" \
              "$pack/assets/sounds/$music" "$pack/assets/sounds/music/set2/$music" \
              "$pack/assets/options/$stem.png" "$pack/assets/options/large/$stem.png"; do
    if [[ -e $path || -L $path ]]; then
      cha_usb_path "$pack" "$path" && [[ -f $path ]] || return 1
      hash=$(sha256sum -- "$path") || return 1
      hashes+=("${hash%% *}")
    else
      hashes+=(-)
    fi
  done
  printf '%s\n' 'USB list copy' "$key" "$rom_hash" "${hashes[@]}" | sha256sum
)

cha_library_import() {
  local id=$1 pack=$2 list=$3 filename=$4
  local key=${filename##*/}
  key=${key,,}
  local rom row=${5:-} identity record old_ref core=- value
  local rom_dir=$pack/roms/$list
  if [[ $list == . ]]; then rom_dir=$pack; fi
  rom=$rom_dir/$filename
  [[ $(cha_library_title "$id") && -s $rom && ! -L $rom ]] && cha_game_archive_key "$key" || return 1
  if [[ ! $row && -r $pack/$list.txt ]]; then
    row=$(awk -v k="$key" '
      NF>=9 && tolower($6)==k {gsub(/[[:cntrl:]]/, " "); $6=k; print; direct=1; exit}
      NF>=9 && $6~/^md_[a-z0-9_]+$/ && substr($6,4) ".zip"==k {alias=$0}
      END {if (!direct && alias!="") {gsub(/[[:cntrl:]]/, " ", alias); print alias}}
    ' "$pack/$list.txt")
  fi
  [[ $row ]] || row="A 0 B 0000 ${key%.*}.png $key ${key%.*}.ogg 0 ${key%.*}"
  read -r _ _ _ _ _ key _ _ _ <<< "$row"
  local rom_hash
  rom_hash=$(sha256sum -- "$rom") || return 1
  rom_hash=${rom_hash%% *}
  if [[ ${CHA_IMPORT_WHOLE_LIST:-0} == 1 ]]; then
    identity=$(cha_library_copy_identity "$key" "$rom" "$rom_hash" "$pack" "$row") || return 1
  else
    identity=$(printf '%s\n%s\n' "$key" "$rom_hash" | sha256sum) || return 1
  fi
  identity=${identity%% *}
  record=$(cha_library_row "$id" "$key")
  if [[ $record ]]; then
    old_ref=$(cut -f3 <<< "$record")
    local current=
    case $old_ref in
      stock) current=${CHA_ROOT:-}/usr/share/roms/$key;;
      legacy:*) current=${CHA_ROOT:-}/usr/share/roms/${old_ref#legacy:}/$key;;
    esac
    if [[ $current && -f $current ]] && cmp -s -- "$rom" "$current"; then return 0; fi
    [[ $old_ref == "$identity" ]] || return 3
  fi
  cha_library_store_game "$identity" "$key" "$rom" "$pack" "$row" || return 1
  [[ ! $record ]] || return 0
  value=$(cha_core_read "$pack/$list.cores.tsv" | awk -F '\t' -v k="$key" 'tolower($1)==k {print $2; exit}')
  if cha_snes_rom_key "$key" && [[ ! $value && ${CHA_IMPORT_LIST_DEFAULT:-0} != 1 &&
        -s $pack/$list.default-core && ! -L $pack/$list.default-core ]]; then
    IFS= read -r value < "$pack/$list.default-core" || value=
    case $value in device:*|usb:*) ;; *) value=;; esac
  fi
  if [[ $value ]]; then
    local imported_core
    if [[ $value == factory ]]; then
      core=factory
    elif imported_core=$(cha_core_resolve "$pack/patches" "$value"); then
      core=$(cha_core_publish "$imported_core" "$(cha_core_device_dir)" "${imported_core##*/}") || return 1
    elif cha_snes_rom_key "$key" || [[ ${CHA_IMPORT_WHOLE_LIST:-0} == 1 ]]; then
      printf 'Unavailable core for %s: %s\n' "$key" "$value" >&2
      return 1
    fi
  fi
  printf 'E\t%s\t%s\t%s\t%s\t%s\n' "$id" "$identity" "$key" "$core" "$row" >> "$CHA_LIBRARY_STATE" || return 1
  if [[ -s $pack/$list.metadata.tsv && ! -L $pack/$list.metadata.tsv ]]; then
    LC_ALL=C awk -F '\t' -v id="$id" -v ref="$identity" -v k="$key" '
      $1=="M" && $2=="usb" && tolower($4)==k && NF==6 && $5~/^[a-z0-9_-]+$/ &&
      length($5)<24 && $6!~/[[:cntrl:]]/ && length($6)<64 {
        OFS=FS; $2=id; $3=ref; $4=k; print; exit
      }
    ' "$pack/$list.metadata.tsv" >> "$CHA_LIBRARY_STATE" || return 1
  fi
  if [[ ( $core != - || ${CHA_IMPORT_WHOLE_LIST:-0} == 1 ) && -s $pack/$list.core-options.tsv && ! -L $pack/$list.core-options.tsv ]]; then
    LC_ALL=C awk -F '\t' -v id="$id" -v ref="$identity" -v k="$key" '
      BEGIN {OFS=FS}
      tolower($1)==k && NF==3 && $2~/^[a-zA-Z0-9_.-]+$/ && length($2)<192 &&
      $3~/^[a-zA-Z0-9_.+-]+$/ && length($3)<256 && !seen[$2]++ {
        print "O",id,ref,k,$2,$3
      }
    ' "$pack/$list.core-options.tsv" >> "$CHA_LIBRARY_STATE" || return 1
  fi
}

cha_library_import_complete() {
  local id=$1 pack=$2 list=$3 selected core key CHA_IMPORT_LIST_DEFAULT=1
  shift 3
  [[ $(cha_library_title "$id") && ! $(cha_library_rows E "$id") &&
     -s $pack/$list.default-core && ! -L $pack/$list.default-core ]] || return 1
  IFS= read -r selected < "$pack/$list.default-core" || return 1
  if [[ $selected == factory ]]; then
    core=factory
  else
    [[ $selected == usb:* || $selected == device:* ]] || return 1
    selected=$(cha_core_resolve "$pack/patches" "$selected") || return 1
    core=$(cha_core_publish "$selected" "$(cha_core_device_dir)" "${selected##*/}") || return 1
  fi
  cha_library_edit_field L "$id" '' 4 "$core" || return 1
  for key in "$@"; do
    cha_library_import "$id" "$pack" "$list" "$key" || return $?
  done
}

cha_library_restore() {
  local root=${CHA_ROOT:-} baseline backup
  baseline=$root/opt/capcom/cha-original-16.txt
  [[ $(cha_core_games "$baseline" | wc -l) -eq 16 ]] || return 1
  backup=$(mktemp -d "$CHA_LIBRARY/backups/original-16.XXXXXX") || return 1
  cp -- "$root/opt/capcom/assets/games.txt" "$backup/games.txt" &&
    cp -- "$CHA_LIBRARY_STATE" "$backup/catalogue.tsv" || return 1
  if [[ -f $root$CHA_MAIN_CORE_FILE ]]; then
    cp -- "$root$CHA_MAIN_CORE_FILE" "$backup/main.cores.tsv" || return 1
  fi
  cha_library_capture_main &&
    cha_library_remove_entries main '' &&
    cha_library_clear_bios main &&
    cha_library_edit_field L main '' 4 factory &&
    cha_library_edit_field L main '' 5 restored &&
    cha_library_write_entries main "$baseline" stock /dev/null
}

cha_library_delete() {
  local ref=$1 expected=$2
  [[ $ref =~ ^[a-f0-9]{64}$ ]] || return 1
  [[ $(cha_library_rows E | awk -F '\t' -v r="$ref" '$3==r') == "$expected" ]] || return 3
  cha_library_deleted=$(cha_library_rows G "$ref")
  cha_library_deleted_dependencies=$(cha_library_migration_hashes "$ref")
  cha_library_deleted_dependencies+=$'\n'$(cha_library_rows T "$ref" | cut -f3)
  [[ $cha_library_deleted ]] && cha_library_remove_entries '' '' "$ref"
}

cha_library_prune_deleted() {
  local type ref key rom bios art music small large hash
  IFS=$'\t' read -r type ref key rom bios art music small large _ <<< "$1"
  local -a dependencies=()
  mapfile -t dependencies <<< "${cha_library_deleted_dependencies:-}"
  for hash in "$rom" "$bios" "$art" "$music" "$small" "$large" "${dependencies[@]}"; do
    [[ $hash =~ ^[a-f0-9]{64}$ ]] || continue
    cha_library_blob_used "$hash" "$ref" && continue
    rm -f -- "$CHA_LIBRARY/roms/$hash" "$CHA_LIBRARY/media/$hash" || return 1
  done
  sync
}

cha_library_migration_hashes() {
  local origin
  origin=$(awk -F '\t' -v r="$1" '$1=="X" && $5==r {print $2; exit}' "$CHA_LIBRARY_STATE")
  [[ $origin ]] || return 0
  awk -F '\t' -v o="$origin" '($1=="X" || $1=="D") && $2==o {print $4}' "$CHA_LIBRARY_STATE"
}

cha_library_blob_used() {
  awk -F '\t' -v h="$1" -v except="$2" '
    $1=="G" && $2!=except {active[$2]=1; for (i=4;i<=9;i++) if ($i==h) found=1}
    $1=="T" && $2!=except && $3==h {found=1}
    $1=="B" && $3==h {found=1}
    $1=="X" {origin[$5]=$2; if ($4==h) needs[$2]=1}
    $1=="D" && $4==h {needs[$2]=1}
    END {
      for (id in active) if (origin[id] in needs) found=1
      exit !found
    }
  ' "$CHA_LIBRARY_STATE"
}

cha_library_legacy_id() {
  local hash
  hash=$(printf 'legacy:%s' "$1" | sha256sum) || return 1
  printf '%s\n' "${hash:0:20}"
}

cha_library_legacy_catalogues() {
  local root=${CHA_ROOT:-} file origin
  for file in "$root"/.choko/*.txt; do
    [[ -s $file ]] || continue
    origin=${file##*/}; origin=${origin%.txt}
    [[ $origin != *[[:cntrl:]]* && -d $root/usr/share/roms/$origin &&
       ! -L $root/usr/share/roms/$origin ]] || continue
    printf '%s\t%s\n' "$origin" "$file"
  done
}

cha_library_migrate_legacy() {
  local origin=$1 root=${CHA_ROOT:-} id dir key row rom digest identity work
  [[ $origin && $origin != */* && $origin != . && $origin != .. && $origin != *[[:cntrl:]]* ]] || return 1
  dir=$root/usr/share/roms/$origin
  if [[ $(readlink -f -- "$dir") != "$dir" || ! -d $dir ]]; then
    printf 'Could not open the older ROM folder.\n' >&2
    return 1
  fi
  id=$(cha_library_legacy_id "$origin")
  cha_library_list_deleted "$id" && return 1
  if [[ ! $(cha_library_title "$id") ]]; then
    cha_library_capture_legacy "$id" "$origin" ||
      { printf 'Could not read this older list or its core settings.\n' >&2; return 1; }
  fi
  work=$(mktemp "$CHA_LIBRARY/migration.XXXXXX") || return 1
  local rows
  rows=$(awk -F '\t' -v ref="legacy:$origin" '$1=="E" && $3==ref && !seen[$4]++ {print $4 "\t" $6}' "$CHA_LIBRARY_STATE")
  if [[ ! $rows ]]; then
    rm -f -- "$work"
    [[ $(cha_library_rows X "$origin") ]]
    return
  fi
  local failed=0
  local -A migrated=()
  while IFS=$'\t' read -r key row; do
    rom=$dir/$key
    if ! cha_core_key "$key" || [[ $key != *.zip || ! -s $rom || -L $rom ]]; then
      printf 'Missing or unsupported ROM file: %s\n' "$key" >&2
      failed=1; break
    fi
    digest=$(sha256sum -- "$rom") || { failed=1; break; }
    digest=${digest%% *}
    # Keep any legacy-specific media selection while sharing identical ROM bytes.
    identity=$(printf 'legacy media\n%s\n%s\n%s\n' "$origin" "$key" "$digest" | sha256sum) ||
      { failed=1; break; }
    identity=${identity%% *}
    if ! cha_library_store_game "$identity" "$key" "$rom" "$root/.choko" "$row" link ||
       [[ $(cha_library_rows G "$identity" | cut -f4) != "$digest" ]] ||
       ! cmp -s -- "$rom" "$CHA_LIBRARY/roms/$digest"; then
      printf 'Could not store or verify %s in the shared library.\n' "$key" >&2
      failed=1; break
    fi
    printf '%s\t%s\n' "$key" "$identity" >> "$work" || { failed=1; break; }
    migrated[$key]=1
    if ! cha_library_rows X "$origin" | awk -F '\t' -v k="$key" -v h="$digest" '$3==k && $4==h {found=1} END {exit !found}'; then
      printf 'X\t%s\t%s\t%s\t%s\n' "$origin" "$key" "$digest" "$identity" >> "$CHA_LIBRARY_STATE" ||
        { failed=1; break; }
    fi
  done <<< "$rows"
  if ((!failed)); then
    for rom in "$dir/"*.zip; do
      [[ -f $rom ]] || continue
      key=${rom##*/}
      [[ ! ${migrated[$key]:-} ]] || continue
      if ! cha_core_key "$key" || ! digest=$(cha_library_publish "$rom" "$CHA_LIBRARY/roms" link); then
        printf 'Could not copy supporting ROM file: %s\n' "$key" >&2
        failed=1; break
      fi
      printf 'D\t%s\t%s\t%s\n' "$origin" "$key" "$digest" >> "$CHA_LIBRARY_STATE" ||
        { failed=1; break; }
    done
  fi
  local output=$work.state
  if ((!failed)) && awk -F '\t' -v ref="legacy:$origin" '
    BEGIN {OFS=FS} FILENAME==ARGV[1] {translated[$1]=$2; next}
    ($1=="E" || $1=="M") && $3==ref && ($4 in translated) {$3=translated[$4]}
    {print}
  ' "$work" "$CHA_LIBRARY_STATE" > "$output" &&
    mv -f -- "$output" "$CHA_LIBRARY_STATE" &&
    cha_library_edit_field L "$id" '' 6 "$origin"; then
    rm -f -- "$work"
    cha_library_copy_legacy_saves "$dir" "$CHA_LIBRARY/saves/$id" ||
      { printf 'Could not transfer the older save files.\n' >&2; return 1; }
    return
  fi
  rm -f -- "$work" "$output"
  return 1
}

cha_library_prepare_release() {
  local origin=$1 root=${CHA_ROOT:-} dir key digest file records
  [[ $origin && $origin != */* && $origin != . && $origin != .. && $origin != *[[:cntrl:]]* ]] || return 1
  dir=$root/usr/share/roms/$origin
  [[ $(readlink -f -- "$dir") == "$dir" && -d $dir ]] || return 1
  [[ $(cha_library_rows X "$origin") ]] || return 1
  records=$(awk -F '\t' -v o="$origin" '($1=="X" || $1=="D") && $2==o' "$CHA_LIBRARY_STATE")
  cha_library_release_set=
  # Keep old files if a custom launcher explicitly uses this folder.
  if grep -Fqs -- "$dir" "$root"/.choko/*.sh; then return 1; fi
  [[ ! $(cha_library_rows E | awk -F '\t' -v ref="legacy:$origin" '$3==ref {print; exit}') ]] || return 1
  for file in "$dir/"*.zip; do
    [[ -f $file ]] || continue
    key=${file##*/}
    [[ ! -L $file ]] && cha_core_key "$key" || return 1
    digest=$(sha256sum -- "$file") || return 1
    digest=${digest%% *}
    awk -F '\t' -v k="$key" -v h="$digest" '$3==k && $4==h {found=1} END {exit !found}' <<< "$records" ||
      return 1
    [[ -f $CHA_LIBRARY/roms/$digest ]] && cmp -s -- "$file" "$CHA_LIBRARY/roms/$digest" || return 1
    cha_library_release_set+="${file}"$'\t'"${digest}"$'\n'
  done
}

cha_library_finish_release() {
  local file digest
  while IFS=$'\t' read -r file digest; do
    [[ $file ]] || continue
    [[ -f $file && ! -L $file && -f $CHA_LIBRARY/roms/$digest ]] &&
      cmp -s -- "$file" "$CHA_LIBRARY/roms/$digest" && rm -f -- "$file" || return 1
  done <<< "$cha_library_release_set"
  sync
}

cha_library_legacy_refs() {
  cha_library_rows E | awk -F '\t' -v ref="legacy:$1" -v key="$2" '$3==ref && $4==key'
}

cha_library_delete_legacy() {
  local origin=$1 key=$2 expected=$3 catalogue=$4 root=${CHA_ROOT:-} tmp
  [[ $origin && $origin != */* && $origin != . && $origin != .. && $origin != *[[:cntrl:]]* ]] &&
    cha_core_key "$key" && [[ $key == *.zip ]] || return 1
  [[ $catalogue == "$root/.choko/$origin.txt" ]] || return 1
  local file=$root/usr/share/roms/$origin/$key
  [[ -f $file && ! -L $file && ! -L ${file%/*} ]] || return 1
  [[ $(readlink -f -- "$file") == "$file" ]] || return 1
  [[ $(cha_library_legacy_refs "$origin" "$key") == "$expected" ]] || return 3
  cha_library_legacy_media_row=$(awk -v k="$key" '$6==k {print; exit}' "$catalogue")
  [[ $cha_library_legacy_media_row ]] || return 1
  tmp=$(mktemp "$CHA_LIBRARY/legacy.XXXXXX") || return 1
  if ! awk -F '\t' -v ref="legacy:$origin" -v key="$key" '
    ($1=="E" || $1=="M") && $3==ref && $4==key {next} {print}
  ' "$CHA_LIBRARY_STATE" > "$tmp" || ! mv -f -- "$tmp" "$CHA_LIBRARY_STATE"; then
    rm -f -- "$tmp"
    return 1
  fi
  cha_library_legacy_file=$file cha_library_legacy_key=$key
}

cha_library_finish_legacy_delete() {
  local root=${CHA_ROOT:-} origin catalogue row art music index value path
  rm -f -- "$cha_library_legacy_file" || return 1
  [[ $(readlink -f -- "$root/.choko/assets") == "$root/.choko/assets" ]] || { sync; return; }
  read -r _ _ _ _ art _ music _ _ <<< "$cha_library_legacy_media_row"
  for path in "games/$art" "sounds/$music" "sounds/music/set2/$music" \
              "options/${cha_library_legacy_key%.zip}.png" "options/large/${cha_library_legacy_key%.zip}.png"; do
    value=${path##*/}
    [[ $value =~ ^[a-zA-Z0-9_.+-]+$ ]] || continue
    case $path in games/*) index=5;; sounds/*) index=7;; *) index=6; value=${value%.png}.zip;; esac
    if (
      while IFS=$'\t' read -r origin catalogue; do
        # Only count rows backed by another installed legacy ROM.
        while IFS= read -r row; do
          [[ -f $root/usr/share/roms/$origin/$row ]] && exit 0
        done < <(awk -v f="$index" -v v="$value" '$f==v {print $6}' "$catalogue")
      done < <(cha_library_legacy_catalogues)
      exit 1
    ); then continue; fi
    if [[ $(readlink -f -- "$root/.choko/assets/${path%/*}") == "$root/.choko/assets/${path%/*}" ]]; then
      rm -f -- "$root/.choko/assets/$path" || return 1
    fi
  done
  sync
}

cha_library_legacy_core() {
  local name=$1 root=${CHA_ROOT:-} folder marker candidate
  local patches=$root/.choko/patches
  [[ $name && $name != */* && $name != *[[:cntrl:]]* && $name != . && $name != .. ]] || return 1
  [[ ! -f $patches/$name/capcom && ! -f $patches/default/capcom ]] || return 1
  if [[ $(cat "$root/.choko/$name.default-core" 2>/dev/null) == device ]]; then
    printf '%s\n' -
  else
    for folder in "$patches/$name" "$patches/default" "$patches"; do
      for marker in "$folder/"*.core.conf; do
        [[ -f $marker ]] || continue
        marker=${marker##*/}
        candidate=$patches/${marker%.core.conf}
        if cha_core_available "$candidate"; then
          printf '%s\n' "$candidate"; return
        fi
      done
      candidate=$folder/fba_libretro.so
      if cha_core_available "$candidate"; then
        printf '%s\n' "$candidate"; return
      fi
    done
    printf '%s\n' factory
  fi
}

cha_library_capture_legacy() {
  local id=$1 name=$2 root=${CHA_ROOT:-} core
  core=$(cha_library_legacy_core "$name") || return 1
  case "$core" in
    factory|-) ;;
    "$root/.choko/patches/${core##*/}") core=${core##*/};;
    *) core=$(cha_core_publish "$core" "$(cha_core_device_dir)" fba_libretro.so) || return 1;;
  esac
  cha_library_capture "$id" "$name" "legacy:$name" "$root/.choko/$name.txt" "$root/.choko/$name.cores.tsv" "$core"
}

cha_library_delete_bytes() {
  local ref=$1 bytes=0 hash folder size seen=' '
  while IFS= read -r hash; do
    [[ $hash =~ ^[a-f0-9]{64}$ && $seen != *" $hash "* ]] || continue
    seen+="$hash "
    cha_library_blob_used "$hash" "$ref" && continue
    for folder in roms media; do
      if size=$(stat -c %s "$CHA_LIBRARY/$folder/$hash" 2>/dev/null); then
        bytes=$((bytes + size))
      fi
    done
  done < <(cha_library_rows G "$ref" | cut -f4-9 | tr '\t' '\n'; cha_library_migration_hashes "$ref")
  printf '%s\n' "$bytes"
}

cha_library_catalogue() {
  cha_library_rows E "$1" | cut -f6-
}

cha_library_set_button_profile() {
  local id=$1 key=$2 profile=$3 row
  [[ $profile == [A-E] ]] || return 1
  row=$(cha_library_row "$id" "$key" | cut -f6-)
  [[ $row =~ ^[[:alpha:]][[:blank:]] ]] || return 1
  cha_library_edit_field E "$id" "$key" 6 "$profile${row:1}"
}

cha_library_set_tag() {
  local id=$1 key=$2 field=$3 value=$4 record ref
  record=$(cha_library_row "$id" "$key")
  [[ $record ]] || return 1
  ref=$(cut -f3 <<< "$record")
  if ! cha_library_rows M "$id" | awk -F '\t' -v k="$key" '$4==k {found=1} END {exit !found}'; then
    printf 'M\t%s\t%s\t%s\t-\t-\n' "$id" "$ref" "$key" >> "$CHA_LIBRARY_STATE" || return 1
  fi
  cha_library_edit_field M "$id" "$key" "$field" "$value"
}

cha_library_metadata() {
  local id=$1 catalogue=$2 include_native=${3:-0} baseline=${CHA_ROOT:-}/opt/capcom/cha-metadata/metadata.tsv
  [[ -r $baseline ]] || baseline=/dev/null
  local restored
  restored=$(cha_library_rows L "$id" | cut -f5)
  if [[ $restored == restored ]]; then baseline=/dev/null; fi
  awk -v include_native="$include_native" '
    BEGIN {
      FS="\t"; OFS=FS
      genre["S"]="Shoot \047em up"; genre["B"]="Beat \047em up"; genre["F"]="Fighter"
      genre["Z"]="Puzzle"; genre["P"]="Platformer"; genre["R"]="Sports"
      platform["1"]="cps1"; platform["2"]="cps2"; platform["3"]="cps3"
    }
    FILENAME==ARGV[1] {
      if (NF==4 && $1 !~ /^#/) {base[$1]=1; sys[$1]=$2; gen[$1]=$3; year[$1]=$4}
      next
    }
    FILENAME==ARGV[2] { if ($5!="-") manualsys[$4]=$5; if ($6!="-") manualgen[$4]=$6; next }
    {
      split($0,row,/[ \t]+/); key=row[6]
      if (key=="") next
      if (!include_native && !(key in base) && !(key in manualsys) && !(key in manualgen) &&
          (row[2]=="1" || row[2]=="2")) next
      s=(key in manualsys ? manualsys[key] : sys[key])
      g=(key in manualgen ? manualgen[key] : gen[key])
      if (s=="") s=(tolower(key) ~ /[.](sfc|smc)$/ ? "console-classic" :
                    (row[2] in platform ? platform[row[2]] : "arcade-classic"))
      if (g=="") g=genre[row[3]]
      y=(key in year ? year[key] : row[4])
      if (y !~ /^[0-9][0-9][0-9][0-9]$/) y="0000"
      if (++count<=256) print key,s,g,y
    }
  ' "$baseline" <(cha_library_rows M "$id") "$catalogue"
}

cha_library_add_stored() {
  local id=$1 ref=$2 key row existing
  key=$(cha_library_rows G "$ref" | cut -f3)
  row=$(cha_library_rows G "$ref" | cut -f10-)
  [[ $key && $row ]] || return 1
  existing=$(cha_library_row "$id" "$key")
  if [[ $existing ]]; then
    [[ $(cut -f3 <<< "$existing") == "$ref" ]] || return 3
  else
    printf 'E\t%s\t%s\t%s\t-\t%s\n' "$id" "$ref" "$key" "$row" >> "$CHA_LIBRARY_STATE"
  fi
}

cha_library_link_tree() {
  local source=$1 target=$2 file name
  [[ -d $source ]] || return 0
  mkdir -p -- "$target" || return 1
  for file in "$source"/*; do
    [[ -e $file ]] || continue
    name=${file##*/}
    if [[ -d $file && ! -L $file ]]; then
      cha_library_link_tree "$file" "$target/$name" || return 1
    else
      ln -sfn -- "$file" "$target/$name" || return 1
    fi
  done
}

cha_library_view() {
  local id=$1 view=$2 ref key core row kind file legacy field art music small large bios rom origin alternate
  local -A bios_refs=() origins=() needed=() selected=() support=()
  while IFS=$'\t' read -r _ origin _ _ ref; do
    if [[ $ref ]]; then origins[$ref]=$origin; fi
  done < <(cha_library_rows X)
  for kind in games sounds options; do
    cha_library_link_tree "$view/base/$kind" "$view/$kind" || return 1
  done
  mkdir -p "$view/options/large" "$view/sounds/music/set2" "$view/roms" || return 1
  for file in "$view/base/roms/"*.zip; do
    [[ ! -f $file ]] || ln -s -- "$file" "$view/roms/${file##*/}" || return 1
  done
  : > "$view/games.txt"; : > "$view/cores.tsv"
  while IFS=$'\t' read -r _ _ ref key core row; do
    case $ref in
      stock) file=$view/base/roms/$key;;
      legacy:*)
        legacy=${ref#legacy:}
        [[ $legacy && $legacy != */* && $legacy != . && $legacy != .. ]] || return 1
        file=$view/base/roms/$legacy/$key
        read -r _ _ _ _ art _ music _ _ <<< "$row"
        for field in "games/$art" "sounds/$music" "sounds/music/set2/$music" \
                     "options/${key%.*}.png" "options/large/${key%.*}.png"; do
          [[ ${field##*/} =~ ^[a-zA-Z0-9_.+-]+$ ]] || return 1
          origin=${CHA_ROOT:-}/.choko/assets/$field
          [[ ! -s $origin ]] || ln -sfn -- "$origin" "$view/$field" || return 1
        done
        if [[ -f $view/base/roms/$legacy/neogeo.zip ]]; then
          bios_refs["$view/base/roms/$legacy/neogeo.zip"]=1
        fi
        ;;
      *)
        [[ $ref =~ ^[a-f0-9]{64}$ ]] || return 1
        if [[ ${origins[$ref]:-} ]]; then needed[${origins[$ref]}]=1; fi
        IFS=$'\t' read -r _ _ _ rom bios art music small large _ < <(cha_library_rows G "$ref") || return 1
        [[ $rom =~ ^[a-f0-9]{64}$ ]] || return 1
        file=$CHA_LIBRARY/roms/$rom
        if [[ $bios =~ ^[a-f0-9]{64}$ ]]; then bios_refs["$CHA_LIBRARY/roms/$bios"]=1; fi
        if [[ $art != - ]]; then
          ln -sfn -- "$CHA_LIBRARY/media/$art" "$view/games/$ref.png" || return 1
          row=$(awk -v a="$ref.png" '{$5=a; print}' <<< "$row")
        elif [[ ! -s $view/games/$(awk '{print $5}' <<< "$row") && -s $view/games/generic.png ]]; then
          row=$(awk '{$5="generic.png"; print}' <<< "$row")
        fi
        alternate=$(cha_library_rows T "$ref" | cut -f3)
        [[ $alternate =~ ^[a-f0-9]{64}$ ]] || alternate=$music
        [[ $music == - ]] || ln -sfn -- "$CHA_LIBRARY/media/$music" "$view/sounds/$ref.ogg" || return 1
        [[ $alternate == - ]] || ln -sfn -- "$CHA_LIBRARY/media/$alternate" "$view/sounds/music/set2/$ref.ogg" || return 1
        if [[ $music != - || $alternate != - ]]; then
          row=$(awk -v a="$ref.ogg" '{$7=a; print}' <<< "$row")
        fi
        if [[ $small != - ]]; then
          ln -sfn -- "$CHA_LIBRARY/media/$small" "$view/options/${key%.*}.png" || return 1
          if cha_snes_rom_key "$key"; then ln -sfn -- "$CHA_LIBRARY/media/$small" "$view/options/$key.png" || return 1; fi
        fi
        if [[ $large != - ]]; then
          ln -sfn -- "$CHA_LIBRARY/media/$large" "$view/options/large/${key%.*}.png" || return 1
          if cha_snes_rom_key "$key"; then ln -sfn -- "$CHA_LIBRARY/media/$large" "$view/options/large/$key.png" || return 1; fi
        fi
        ;;
    esac
    [[ -f $file ]] && ln -sfn -- "$file" "$view/roms/$key" || return 1
    if [[ $key =~ ^md_[a-z0-9_]+$ ]]; then
      local archive=$view/roms/${key#md_}.zip
      if [[ -e $archive && ! $archive -ef $file ]] && ! cmp -s -- "$archive" "$file"; then return 1; fi
      ln -sfn -- "$file" "$archive" || return 1
    fi
    selected[$key]=1
    printf '%s\n' "$row" >> "$view/games.txt" || return 1
    if [[ $core != - ]]; then printf '%s\t%s\n' "$key" "$core" >> "$view/cores.tsv" || return 1; fi
  done < <(cha_library_rows E "$id")
  if ((${#needed[@]})); then
    while IFS=$'\t' read -r _ origin key rom _; do
      [[ ${needed[$origin]:-} && ! ${selected[$key]:-} ]] || continue
      cha_core_key "$key" && [[ $rom =~ ^[a-f0-9]{64}$ ]] || return 1
      if [[ ${support[$key]:-$rom} != "$rom" ]]; then return 1; fi
      support[$key]=$rom
      file=$CHA_LIBRARY/roms/$rom
      [[ -f $file ]] && ln -sfn -- "$file" "$view/roms/$key" || return 1
    done < <(awk -F '\t' '$1=="X" || $1=="D"' "$CHA_LIBRARY_STATE")
  fi
  bios=
  if [[ $(cha_library_rows B "$id") ]]; then
    bios=$(cha_library_bios_override "$id") || return 1
  else
    for file in "${!bios_refs[@]}"; do
      [[ -z $bios ]] || cmp -s -- "$bios" "$file" || return 1
      bios=$file
    done
  fi
  [[ ! $bios ]] || ln -sfn -- "$bios" "$view/roms/neogeo.zip" || return 1
  [[ -s $view/games.txt ]] && cha_library_metadata "$id" "$view/games.txt" > "$view/metadata.tsv"
}

cha_library_copy_save() (
  local source=$1 target=$2 child temporary
  [[ ! -L $source && ! -L $target ]] || return 0
  if [[ -d $source ]]; then
    [[ ! -e $target || -d $target ]] || return 0
    mkdir -p -- "$target" || return 1
    for child in "$source"/*; do
      cha_library_copy_save "$child" "$target/${child##*/}" || return 1
    done
  elif [[ -f $source && ! -e $target ]]; then
    temporary=$(mktemp "${target%/*}/.save.XXXXXX") || return 1
    trap 'rm -f -- "$temporary"' EXIT
    cp -p -- "$source" "$temporary" &&
      cmp -s -- "$source" "$temporary" &&
      mv -n -- "$temporary" "$target" || return 1
  fi
)

cha_library_copy_legacy_saves() {
  local source=$1 target=$2 path
  mkdir -p -- "$target" || return 1
  for path in "$source/"{fba,fbneo,fbalpha2012,cps3} "$source/"*.{sav,srm,state,nv,hi,cfg,opt,fdat}; do
    cha_library_copy_save "$path" "$target/${path##*/}" || return 1
  done
}

cha_library_prepare_saves() {
  local id=$1 view=$2 rom_view=$3 old_save kind file legacy
  # Keep core-created saves on internal storage and regenerate ROM links only.
  if [[ ! -d $rom_view ]]; then
    mkdir -p -- "$rom_view" || return 1
    old_save=$view/base/roms
    if [[ $id != main ]]; then
      legacy=$(cha_library_rows E "$id" | awk -F '\t' '$3 ~ /^legacy:/ {sub(/^legacy:/,"",$3); print $3; exit}')
      if [[ $legacy && $legacy != */* && $legacy != . && $legacy != .. ]]; then old_save=$old_save/$legacy; fi
    fi
    cha_library_copy_legacy_saves "$old_save" "$rom_view" || return 1
  fi
  for file in "$rom_view/"*; do
    cha_game_archive_key "${file##*/}" || continue
    if [[ -L $file ]]; then rm -f -- "$file" || return 1; fi
  done
  for file in "$view/roms/"*; do
    cha_game_archive_key "${file##*/}" || continue
    if [[ -L $file ]]; then ln -sfn -- "$(readlink -- "$file")" "$rom_view/${file##*/}" || return 1; fi
  done
}

cha_library_default_core_path() {
  case $1 in
    factory) return 1;;
    -) cha_device_core_path;;
    *) cha_core_resolve "$(cha_core_device_dir)" "$1";;
  esac
}

cha_library_launch() {
  local id=$1 root=${CHA_ROOT:-} view kind selected default explicit= rom_view=$CHA_LIBRARY/saves/$1
  local -a mounted=() sources=() targets=()
  cha_library_id "$id" && [[ $(cha_library_title "$id") ]] || return 1
  view=$(mktemp -d "${CHA_LIST_RUN:-$root/run}/cha-game-library.XXXXXX") || return 1
  mkdir -p "$view/base"/{roms,games,sounds,options} || return 1
  sources=("$root/usr/share/roms")
  targets=("$view/base/roms")
  for kind in games sounds options; do
    sources+=("$root/opt/capcom/assets/$kind"); targets+=("$view/base/$kind")
  done
  local i failed=0
  for i in "${!sources[@]}"; do
    if ! mount --bind "${sources[i]}" "${targets[i]}"; then failed=1; break; fi
    mounted=("${targets[i]}" "${mounted[@]}")
  done
  if ((!failed)) && cha_library_view "$id" "$view" && cha_library_prepare_saves "$id" "$view" "$rom_view"; then
    sources=("$rom_view"); targets=("$root/usr/share/roms")
    for kind in games sounds options games.txt; do
      sources+=("$view/$kind"); targets+=("$root/opt/capcom/assets/$kind")
    done
    for i in "${!sources[@]}"; do
      if ! mount --bind "${sources[i]}" "${targets[i]}"; then failed=1; break; fi
      mounted=("${targets[i]}" "${mounted[@]}")
    done
    if ((!failed)); then
      default=$(cha_library_rows L "$id" | cut -f4)
      selected=$(cha_library_default_core_path "$default") || selected=
      [[ $default == - ]] || explicit=$selected
      cha_snes_list_core_ready "$view/games.txt" "$view/cores.tsv" "$(cha_core_device_dir)" "$explicit" || failed=1
    fi
    if ((!failed)); then
      ln -sfn -- "$view/metadata.tsv" "${CHA_LIST_RUN:-$root/run}/cha-library-metadata.tsv" || :
      cha_core_preserve_factory "$view/cores.tsv" || :
      [[ ! $selected ]] || cha_bind_core "$selected" || :
      cha_library_rows O "$id" | cut -f4-6 > "$view/core-options.tsv"
      cha_core_activate "$root/opt/capcom/assets/games.txt" "$view/cores.tsv" "$(cha_core_device_dir)" "$view/core-options.tsv"
      return 0
    fi
  fi
  for kind in "${mounted[@]}"; do umount "$kind" || return 1; done
  rm -rf -- "$view"
  return 1
}

cha_library_append_menu() {
  local type id name _ key legacy origin found i prefix='"/.choko/usb_exec.sh" "'
  while IFS=$'\t' read -r type id name _; do
    [[ $id != main ]] && cha_library_id "$id" || continue
    cha_library_list_deleted "$id" && continue
    [[ $(cha_library_catalogue "$id") ]] || continue
    found=0
    for i in "${!_array_menu_lists_exec_paths[@]}"; do
      key=${_array_menu_lists_exec_paths[i]}
      if [[ $key == "$prefix"*'"' ]]; then
        legacy=${key#"$prefix"}; legacy=${legacy%\"}
        if [[ $(cha_library_legacy_id "$legacy") == "$id" ]]; then
          _array_menu_lists_names[i]=$name
          _cha_library_list_ids[$key]=$id
          found=1
          break
        fi
      fi
    done
    if ((!found)); then
      key="cha-library $id"
      origin=$(cha_library_rows L "$id" | cut -f6)
      if [[ $origin ]]; then key="$prefix$origin\""; fi
      _array_menu_lists_names+=("$name")
      _array_menu_lists_exec_paths+=("$key")
      _cha_library_list_ids[$key]=$id
    fi
    ((${#name} <= _var_lenght_of_menu_lists_names)) || _var_lenght_of_menu_lists_names=${#name}
  done < <(cha_library_rows L)
}
