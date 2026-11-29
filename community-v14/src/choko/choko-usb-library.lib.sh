# Standard Automatic Lists packs store their games under roms/<list>.
cha_usb_pack() {
  local pack=$1 root=${CHA_ROOT:-}/mnt
  [[ $pack == "$root/"* && ${pack#"$root/"} != */* &&
     -d $pack && $pack == "$(readlink -f -- "$pack")" && -f $pack/usb_exec.sh ]]
}

cha_usb_list_name() {
  [[ $1 && $1 != */* && $1 != . && $1 != .. && $1 != *[[:cntrl:]]* ]]
}

cha_usb_path() {
  local base=$1 path=$2 relative
  [[ $path == "$base/"* && $path != *[[:cntrl:]]* ]] || return 1
  relative=${path#"$base/"}
  case /$relative/ in *//*|*/./*|*/../*) return 1;; esac
  [[ -d $base && $base == "$(readlink -f -- "$base")" ]] || return 1
  while [[ $path != "$base" ]]; do
    [[ ! -L $path ]] || return 1
    path=${path%/*}
  done
}

cha_usb_file_size() {
  # The factory firmware has BusyBox ls but no stat command.
  LC_ALL=C ls -Ldn -- "$1" | awk '
    $1 ~ /^-/ && $5 ~ /^[0-9]+$/ {print $5; found=1}
    END {exit !found}'
}

cha_usb_state() {
  local digest
  digest=$(printf '%s' "${2,,}" | sha256sum) || return 1
  printf '%s/.cha-usb-lists/%s\n' "$1" "${digest%% *}"
}

cha_usb_list_hidden() {
  local state
  state=$(cha_usb_state "$1" "$2") && [[ -f $state/removed ]]
}

cha_usb_title() {
  local state title
  state=$(cha_usb_state "$1" "$2") || return 1
  if [[ -f $state/title && ! -L $state/title ]] &&
     IFS= read -r title < "$state/title" && cha_library_name "$title"; then
    printf '%s\n' "$title"
  else
    printf '%s\n' "$2"
  fi
}

cha_usb_writable() {
  local pack=$1 name=$2 state probe
  cha_usb_pack "$pack" && cha_usb_list_name "$name" || return 1
  state=$(cha_usb_state "$pack" "$name") || return 1
  cha_usb_path "$pack" "$state" && mkdir -p -- "$state" || return 1
  probe=$(mktemp "$state/.write.XXXXXX") || return 1
  rm -- "$probe"
}

cha_usb_copy_verified() (
  local source=$1 target=$2 stage
  [[ -f $source && ! -L $target && ! -d $target ]] || return 1
  stage=$(mktemp "${target%/*}/.cha-copy.XXXXXX") || return 1
  trap 'rm -f -- "$stage"' EXIT
  cp -- "$source" "$stage" && cmp -s -- "$source" "$stage" &&
    sync && mv -f -- "$stage" "$target" && sync
)

cha_usb_room() {
  local available
  available=$(df -Pk -- "$1" | awk 'END {print $4}') || return 1
  [[ $available =~ ^[0-9]+$ ]] && ((available >= ($2+1023)/1024+64))
}

cha_usb_catalogue_files() {
  local pack=$1 name=$2 catalogue=$3
  LC_ALL=C awk -v name="$name" '
    function leaf(s) {return s ~ /^[a-zA-Z0-9_.+-]+$/ && s!="." && s!=".."}
    NF>=9 && $1 !~ /^#/ {
      key=$6; stem=key
      if (leaf(key) && tolower(key) ~ /[.](zip|sfc|smc)$/) {
        sub(/\.[^.]+$/, "", stem); print "roms/" name "/" key
      }
      if (leaf($5)) print "assets/games/" $5
      if (leaf($7)) {
        print "assets/sounds/" $7
        print "assets/sounds/music/set2/" $7
      }
      if (leaf(stem)) {
        print "assets/options/" stem ".png"
        print "assets/options/large/" stem ".png"
      }
    }' "$catalogue"
}

# Protect implicit BIOS, unmanaged save files and files from unreadable or custom lists.
cha_usb_cleanup_plan() (
  local pack=$1 name=$2 catalogue=$3 other label path digest bytes
  local -A used=() listed=()
  local assets_known=1 custom=0
  cha_usb_pack "$pack" && cha_usb_list_name "$name" &&
    [[ -f $catalogue && ! -L $catalogue ]] || return 1
  for other in "$pack"/games??.sh; do
    [[ -f $other ]] || continue
    case ${other##*/} in games1I.sh|games1S.sh) ;; *) custom=1;; esac
  done
  # A custom launcher can refer to arbitrary files, including another list's ROMs.
  if ((custom)); then return 0; fi
  for other in "$pack"/roms/*; do
    [[ -d $other ]] || continue
    label=${other##*/}
    [[ ${label,,} != "${name,,}" ]] || continue
    if [[ -L $other || ! -r $pack/$label.txt || -L $pack/$label.txt ]]; then
      assets_known=0
      continue
    fi
    while IFS= read -r path; do used[${path,,}]=1; done < <(cha_usb_catalogue_files "$pack" "$label" "$pack/$label.txt")
  done
  # Additional catalogues (including offline or hidden lists with retained files).
  for other in "$pack"/*.txt; do
    [[ -f $other && $other != "$pack/$name.txt" && $other != "$pack/games_all.txt" ]] || continue
    label=${other##*/}; label=${label%.txt}
    if [[ -L $other || ! -r $other ]]; then assets_known=0; continue; fi
    while IFS= read -r path; do used[${path,,}]=1; done < <(cha_usb_catalogue_files "$pack" "$label" "$other")
  done
  while IFS= read -r path; do
    [[ $path && ! ${listed[${path,,}]:-} && ! ${used[${path,,}]:-} ]] || continue
    listed[${path,,}]=1
    case ${path,,} in
      */neogeo.zip|*/pgm.zip|*/generic.png|*/options_reg.png|*/options_over.png) continue;;
      assets/*) ((assets_known)) || continue;;
      roms/*)
        # Match the regular ROM enumerator so implicit BIOS archives stay in place.
        local lower=${path,,}
        case ${lower##*/} in
          neocdz.zip|decocass.zip|isgsm.zip|midssio.zip|skns.zip|ym2608.zip|cchip.zip|bubsys.zip|namcoc6[89].zip|namcoc70.zip|namcoc75.zip|coleco.zip|fdsbios.zip|msx.zip|ngp.zip|spec128.zip|channelf.zip) continue;;
        esac;;
    esac
    cha_usb_path "$pack" "$pack/$path" && [[ -f $pack/$path ]] || continue
    [[ $(LC_ALL=C ls -dn -- "$pack/$path" | awk '{print $2}') == 1 ]] || continue
    digest=$(sha256sum -- "$pack/$path") || return 1
    bytes=$(cha_usb_file_size "$pack/$path") || return 1
    printf '%s\t%s\t%s\n' "${digest%% *}" "$bytes" "$path"
  done < <(cha_usb_catalogue_files "$pack" "$name" "$catalogue")
)

cha_usb_hide_list() {
  local pack=$1 name=$2 state
  cha_usb_writable "$pack" "$name" || return 1
  state=$(cha_usb_state "$pack" "$name") || return 1
  if [[ -f $state/removed ]]; then return 0; fi
  [[ ! -e $state/merge && ! -L $state/merge ]] || return 1
  cha_write_core_setting "$state/removed" "$name"
}

cha_usb_clean_list() (
  local pack=$1 name=$2 preview=$3 state catalogue plan digest bytes path current sidecar
  cha_usb_writable "$pack" "$name" || return 1
  state=$(cha_usb_state "$pack" "$name") || return 1
  [[ ! -e $state/merge && ! -L $state/merge ]] || return 1
  catalogue=$pack/$name.txt
  if [[ -f $state/catalogue.txt ]]; then catalogue=$state/catalogue.txt; fi
  plan=$(cha_usb_cleanup_plan "$pack" "$name" "$catalogue") || return 1
  [[ $plan == "$preview" ]] || return 3
  if [[ ! -f $state/catalogue.txt ]]; then cha_usb_copy_verified "$catalogue" "$state/catalogue.txt" || return 1; fi
  cha_write_core_setting "$state/cleanup" pending && cha_usb_hide_list "$pack" "$name" || return 1
  while IFS=$'\t' read -r digest bytes path; do
    [[ $path ]] || continue
    cha_usb_path "$pack" "$pack/$path" || return 1
    current=$(sha256sum -- "$pack/$path") || return 1
    [[ ${current%% *} == "$digest" ]] || return 3
    rm -- "$pack/$path" || return 1
  done <<< "$plan"
  for sidecar in .txt .cores.tsv .default-core .metadata.tsv; do
    cha_usb_path "$pack" "$pack/$name$sidecar" || return 1
    rm -f -- "$pack/$name$sidecar" || return 1
  done
  rmdir -- "$pack/roms/$name" 2>/dev/null || :
  cha_write_core_setting "$state/cleanup" done
)

cha_usb_restore_list() {
  local pack=$1 name=$2 state
  cha_usb_writable "$pack" "$name" || return 1
  state=$(cha_usb_state "$pack" "$name") || return 1
  [[ -d $pack/roms/$name && ! -f $state/cleanup ]] || return 1
  rm -- "$state/removed" && sync
}

cha_usb_duplicate() (
  local pack=$1 name=$2 target=$3 candidate stage path bytes=0 size suffix from
  cha_library_name "$target" && cha_usb_writable "$pack" "$name" || return 1
  [[ ${target,,} != games[12][a-f] && ${target,,} != games_all && $target != *[.\ ] ]] || return 1
  for candidate in "$pack/roms/"* "$pack/"*.txt; do
    [[ -e $candidate ]] || continue
    candidate=${candidate##*/}; candidate=${candidate%.txt}
    [[ ${candidate,,} != "${target,,}" ]] || return 3
  done
  for suffix in .txt .cores.tsv .default-core .metadata.tsv; do
    [[ ! -e $pack/$target$suffix && ! -L $pack/$target$suffix ]] || return 3
  done
  cha_usb_list_hidden "$pack" "$target" && return 3
  [[ -s $pack/$name.txt ]] || return 1
  stage=$(mktemp -d "$pack/.cha-usb-lists/.duplicate.XXXXXX") || return 1
  trap 'rm -rf -- "$stage"' EXIT
  mkdir -- "$stage/roms" || return 1
  while IFS= read -r -d '' path; do
    size=$(cha_usb_file_size "$path") || return 1
    bytes=$((bytes+size))
  done < <(find "$pack/roms/$name" -maxdepth 2 -type f \( -iname '*.zip' -o -iname '*.sfc' -o -iname '*.smc' \) -print0)
  cha_usb_room "$pack" "$bytes" || return 4
  while IFS= read -r -d '' path; do
    candidate=$stage/roms/${path#"$pack/roms/$name/"}
    cha_usb_path "$stage" "$candidate" && mkdir -p -- "${candidate%/*}" &&
      cha_usb_copy_verified "$path" "$candidate" || return 1
  done < <(find "$pack/roms/$name" -maxdepth 2 -type f \( -iname '*.zip' -o -iname '*.sfc' -o -iname '*.smc' \) -print0)
  for suffix in .txt .cores.tsv .default-core .metadata.tsv; do
    path=$pack/$name$suffix
    [[ ! -f $path ]] || { [[ ! -L $path ]] && cha_usb_copy_verified "$path" "$stage/list$suffix"; } || return 1
  done
  from=$(cha_usb_state "$pack" "$name") || return 1
  for path in "$from/excluded/"*; do
    [[ -f $path && ! -L $path ]] || continue
    cha_usb_exclude_game "$pack" "$target" "${path##*/}" || return 1
  done
  if [[ ! -f $stage/list.default-core ]]; then
    candidate=$(cha_core_matrix_choko_core "$pack/patches" "$name")
    if [[ -f $pack/patches/$name/$candidate && ! -L $pack/patches/$name/$candidate ]]; then
      # Choko can keep a distinct core binary in a list-specific patches folder.
      cha_usb_path "$pack" "$pack/patches/$target/$candidate" &&
        mkdir -p -- "$pack/patches/$target" &&
        cha_usb_copy_verified "$pack/patches/$name/$candidate" "$pack/patches/$target/$candidate" || return 1
    elif [[ -f $pack/patches/$name/$candidate.core.conf ]] && cha_core_resolve "$pack/patches" "usb:$candidate" >/dev/null; then
      printf 'usb:%s\n' "$candidate" > "$stage/list.default-core" || return 1
    fi
  fi
  for suffix in .txt .cores.tsv .default-core .metadata.tsv; do
    [[ ! -f $stage/list$suffix ]] || mv -n -- "$stage/list$suffix" "$pack/$target$suffix" || return 1
  done
  [[ ! -e $pack/roms/$target && ! -L $pack/roms/$target ]] &&
    mv -- "$stage/roms" "$pack/roms/$target" && sync
)

cha_usb_exclude_game() {
  local pack=$1 name=$2 key=$3 state
  cha_core_key "$key" && cha_usb_writable "$pack" "$name" || return 1
  state=$(cha_usb_state "$pack" "$name") || return 1
  cha_usb_path "$state" "$state/excluded/$key" &&
    cha_write_core_setting "$state/excluded/$key" "$key"
}

cha_usb_restore_game() {
  local pack=$1 name=$2 key=$3 state
  cha_core_key "$key" && cha_usb_writable "$pack" "$name" || return 1
  state=$(cha_usb_state "$pack" "$name") || return 1
  cha_usb_path "$state" "$state/excluded/$key" &&
    rm -- "$state/excluded/$key" && sync
}

cha_usb_filter_catalogue() {
  local pack=$1 name=$2 catalogue=$3 state
  state=$(cha_usb_state "$pack" "$name") || return 1
  awk 'FILENAME==ARGV[1] {skip[tolower($0)]=1; next}
       !(tolower($6) in skip)' <(for key in "$state/excluded/"*; do
         [[ -f $key && ! -L $key ]] && printf '%s\n' "${key##*/}"
       done) "$catalogue"
}

cha_usb_set_tag() (
  local file=$1 key=$2 field=$3 value=$4 stage previous=/dev/null
  [[ ! -L $file ]] && cha_core_key "$key" || return 1
  if [[ -f $file ]]; then previous=$file; fi
  stage=$(mktemp "${file%/*}/.cha-tag.XXXXXX") || return 1
  trap 'rm -f -- "$stage"' EXIT
  awk -F '\t' -v k="$key" -v f="$field" -v v="$value" '
    BEGIN {OFS=FS}
    $4==k {$f=v; found=1}
    {print}
    END {if (!found) { $0="M\tusb\tusb\t" k "\t-\t-"; $f=v; print }}' "$previous" > "$stage" &&
    cha_usb_copy_verified "$stage" "$file"
)

cha_usb_set_profile() (
  local file=$1 key=$2 profile=$3 stage
  [[ -f $file && ! -L $file && $profile == [A-E] ]] || return 1
  stage=$(mktemp "${file%/*}/.cha-profile.XXXXXX") || return 1
  trap 'rm -f -- "$stage"' EXIT
  awk -v k="$key" -v p="$profile" '$6==k {$1=p; found=1} {print} END {exit !found}' "$file" > "$stage" &&
    cha_usb_copy_verified "$stage" "$file"
)

cha_usb_metadata() (
  local pack=$1 name=$2 catalogue=$3 stage
  local metadata=$pack/$name.metadata.tsv
  if [[ ! -s $metadata || -L $metadata ]]; then
    [[ ${4:-} == raw ]] || return 0
    metadata=/dev/null
  fi
  stage=$(mktemp "${CHA_ROOT:-}/run/.cha-usb-metadata.XXXXXX") || return 1
  trap 'rm -f -- "$stage"' EXIT
  CHA_LIBRARY_STATE=$metadata cha_library_metadata usb "$catalogue" > "$stage" &&
    mv -f -- "$stage" "${CHA_LIST_RUN:-${CHA_ROOT:-}/run}/cha-library-metadata.tsv"
)

cha_usb_list_entry() {
  local entry=$1 catalogue=${_cha_core_lists[$1]:-} root=${CHA_ROOT:-}
  if [[ ${_cha_core_modes[$entry]:-standard} != standard ||
        $catalogue != "$root"/mnt/*/*.txt || "${_cha_core_dirs[$entry]:-}" != "${catalogue%/*}/patches" ]]; then return 1; fi
  local name=${catalogue##*/} pack=${catalogue%/*}
  cha_usb_pack "$pack" && cha_usb_path "$pack" "$catalogue" &&
    cha_usb_path "$pack" "$pack/roms/${name%.txt}" && [[ -d $pack/roms/${name%.txt} ]]
}

cha_usb_copy_to_internal() (
  local id=$1 pack=$2 name=$3 source rom_dir state title selected=choko default=factory core= path db line key lookup leaf
  local profile system genre year art music flags label
  local CHA_IMPORT_LIST_DEFAULT=1 CHA_IMPORT_WHOLE_LIST=1
  local -a ids labels origins
  local -A available=() copied=()
  cha_usb_pack "$pack" && cha_usb_list_name "$name" || return 1
  rom_dir=$pack/roms/$name
  source=$pack/$name.txt
  cha_usb_path "$pack" "$rom_dir" && [[ -d $rom_dir ]] && cha_usb_path "$pack" "$source" || return 1
  state=$(cha_usb_state "$pack" "$name") || return 1
  [[ ! -e $state/merge ]] && ! cha_usb_list_hidden "$pack" "$name" || return 1
  title=$(cha_usb_title "$pack" "$name") || return 1
  cha_library_name "$title" || return 5
  cha_library_choices
  for line in "${labels[@]}"; do
    [[ ${line,,} != "${title,,}" ]] || return 3
  done

  local work
  work=$(mktemp -d "${CHA_ROOT:-}/run/cha-copy-usb-list.XXXXXX") || return 1
  trap 'rm -f -- "$work/generated.txt" "$work/list.txt" "$work/plan.tsv"; rmdir -- "$work"' EXIT
  if [[ ! -s $source ]]; then
    db=$pack/games_all.txt
    [[ -f $db && ! -L $db ]] || db=/dev/null
    cha_list_generate_catalogue "$rom_dir" /dev/null "$db" > "$work/generated.txt" || return 1
    source=$work/generated.txt
  fi
  cha_usb_filter_catalogue "$pack" "$name" "$source" > "$work/list.txt" || return 1
  [[ $(cha_core_games "$work/list.txt") ]] || return 2
  while IFS= read -r path; do
    [[ -n $path && ! ${available[${path,,}]:-} ]] || return 1
    available[${path,,}]=$path
  done < <(cha_list_rom_keys "$rom_dir")

  while IFS= read -r line; do
    read -r profile system genre year art key music flags label <<< "$line"
    [[ $profile && $profile != \#* ]] || continue
    [[ $label ]] || return 1
    lookup=${key,,}
    if [[ $lookup =~ ^md_[a-z0-9_]+$ ]]; then lookup=${lookup#md_}.zip; fi
    path=${available[$lookup]:-}
    if [[ ! $path ]] || ! cha_usb_path "$pack" "$rom_dir/$path"; then
      printf 'Could not find the ROM for %s on USB.\n' "$key" >&2
      return 1
    fi
    leaf=${key##*/}
    cha_core_key "${leaf,,}" && [[ ! ${copied[${leaf,,}]:-} ]] || return 1
    copied[${leaf,,}]=1
    printf '%s\t%s %s %s %s %s %s %s %s %s\n' "$path" "$profile" "$system" "$genre" "$year" "$art" \
      "${leaf,,}" "$music" "$flags" "${label%$'\r'}" >> "$work/plan.tsv" || return 1
  done < "$work/list.txt"
  [[ -s $work/plan.tsv ]] || return 2

  local setting=$pack/$name.default-core
  if [[ -e $setting || -L $setting ]]; then
    [[ -f $setting && ! -L $setting ]] || return 1
    IFS= read -r selected < "$setting" || [[ $selected ]] || return 4
    selected=${selected%$'\r'}
  fi
  case "$selected" in
    factory) ;;
    device) default=-;;
    choko) core=$(cha_core_usb_choko_path "$pack/patches" "$name") || core=;;
    usb:*|device:*) core=$(cha_core_resolve "$pack/patches" "$selected") || return 4;;
    *) return 4;;
  esac
  if [[ $core ]]; then
    if [[ $core == "$pack/"* ]]; then cha_usb_path "$pack" "$core" || return 4; fi
    default=$(cha_core_publish "$core" "$(cha_core_device_dir)" "${core##*/}") || return 4
  fi
  cha_library_new_list "$id" "$title" "$default" || return 1
  while IFS=$'\t' read -r path line; do
    cha_library_import "$id" "$pack" "$name" "$path" "$line" || return $?
  done < "$work/plan.tsv"
  local support=$pack/$name.support-roms.txt digest ref has_support=0
  local -A dependencies=()
  if [[ -e $support || -L $support ]]; then
    cha_usb_path "$pack" "$support" && [[ -f $support ]] || return 1
    while IFS= read -r leaf; do
      cha_game_archive_key "$leaf" && [[ ${leaf,,} == *.zip && ! ${copied[${leaf,,}]:-} ]] || return 1
      [[ ! ${dependencies[${leaf,,}]:-} ]] || return 1
      dependencies[${leaf,,}]=1
      path=$rom_dir/$leaf
      cha_usb_path "$pack" "$path" && [[ -s $path ]] || return 1
      [[ ${leaf,,} != neogeo.zip ]] || continue
      has_support=1
      digest=$(cha_library_publish "$path" "$CHA_LIBRARY/roms") || return 1
      printf 'D\texport-%s\t%s\t%s\n' "$id" "$leaf" "$digest" >> "$CHA_LIBRARY_STATE" || return 1
    done < "$support"
    if ((has_support)); then
      while IFS=$'\t' read -r _ _ ref leaf _; do
        printf 'X\texport-%s\t%s\t%s\t%s\n' "$id" "$leaf" \
          "$(cha_library_rows G "$ref" | cut -f4)" "$ref" >> "$CHA_LIBRARY_STATE" || return 1
      done < <(cha_library_rows E "$id")
    fi
  fi
)

# Use the standard USB catalogue and core sidecars directly for raw ROMs.
# The upstream arcade launcher discovers ZIPs and binds one arcade core itself.
cha_usb_launch_raw() (
  local pack=$1 name=$2 selected=$3 root=${CHA_ROOT:-} view kind file key art music routes relative target profile
  local system genre year flags title diagram suffix
  local -a mounted=()
  cha_usb_pack "$pack" && cha_usb_list_name "$name" &&
    cha_usb_path "$pack" "$pack/roms/$name" &&
    cha_list_add_new_roms "$pack" "$name" || return 1
  view=$(mktemp -d "${CHA_LIST_RUN:-$root/run}/cha-usb-snes.XXXXXX") || return 1
  local success=0
  cleanup_raw() {
    if ((!success)); then
      local i
      for ((i=${#mounted[@]}-1;i>=0;i--)); do umount "${mounted[i]}" || return; done
      rm -rf -- "$view"
    fi
  }
  trap cleanup_raw EXIT
  raw_bind() {
    mount --bind "$1" "$2" || return 1
    mounted+=("$2")
  }
  routes=$pack/$name.cores.tsv
  cha_usb_filter_catalogue "$pack" "$name" "$pack/$name.txt" > "$view/catalogue.txt" || return 1
  [[ $(cha_core_games "$view/catalogue.txt") ]] &&
    cha_snes_list_core_ready "$view/catalogue.txt" "$routes" "$pack/patches" "$selected" || return 1
  for kind in games sounds options; do
    mkdir -p "$view/base/$kind" "$view/$kind" &&
      raw_bind "$root/opt/capcom/assets/$kind" "$view/base/$kind" &&
      cha_library_link_tree "$view/base/$kind" "$view/$kind" || return 1
  done
  mkdir -p "$view/sounds/music/set2" "$view/options/large" || return 1
  while read -r profile system genre year art key music flags title; do
    [[ $profile && $profile != \#* ]] || continue
    title=${title%$'\r'}
    [[ $art =~ ^[a-zA-Z0-9_.+-]+\.png$ && $music =~ ^[a-zA-Z0-9_.+-]+\.ogg$ ]] || return 1
    cha_game_archive_key "$key" && [[ -s $pack/roms/$name/$key && ! -L $pack/roms/$name/$key ]] || return 1
    for relative in "games/$art" "sounds/$music" "sounds/music/set2/$music" \
                   "options/${key%.*}.png" "options/large/${key%.*}.png"; do
      [[ ${relative##*/} =~ ^[a-zA-Z0-9_.+-]+$ && $relative != *//* ]] || return 1
      file=$pack/assets/$relative
      target=$view/$relative
      if [[ -s $file ]]; then
        cha_usb_path "$pack" "$file" && ln -sfn -- "$file" "$target" || return 1
      fi
    done
    for suffix in '' /large; do
      diagram=$view/options$suffix/${key%.*}.png
      if [[ -s $diagram && ! -e $view/options$suffix/$key.png ]]; then
        ln -sfn -- "$diagram" "$view/options$suffix/$key.png" || return 1
      fi
    done
    if [[ ! -s $view/games/$art && -s $view/games/generic.png ]]; then art=generic.png; fi
    if [[ ! -s $view/sounds/$music && ! -s $view/sounds/music/set2/$music && -s $view/sounds/silent.ogg ]]; then
      music=silent.ogg
    elif [[ ! -s $view/sounds/$music && -s $view/sounds/music/set2/$music ]]; then
      ln -sfn -- "$view/sounds/music/set2/$music" "$view/sounds/$music" || return 1
    fi
    printf '%s %s %s %s %s %s %s %s %s\n' "$profile" "$system" "$genre" "$year" "$art" "$key" "$music" "$flags" "$title" || return 1
  done < "$view/catalogue.txt" > "$view/games.txt"
  for kind in games.txt games sounds options; do
    raw_bind "$view/$kind" "$root/opt/capcom/assets/$kind" || return 1
  done
  raw_bind "$pack/roms/$name" "$root/usr/share/roms" || return 1
  cha_usb_metadata "$pack" "$name" "$view/games.txt" raw || return 1
  if [[ $selected ]]; then
    raw_bind "$selected" "$root/usr/lib/libretro/fba_libretro.so" || return 1
  fi
  cha_core_activate "$view/games.txt" "$routes" "$pack/patches" "$pack/$name.core-options.tsv"
  success=1
)

cha_usb_apply_list() (
  local catalogue=${_cha_core_lists[$1]} pack name path state active=${CHA_ROOT:-}/opt/capcom/assets/games.txt
  pack=${catalogue%/*}; name=${catalogue##*/}; name=${name%.txt}
  state=$(cha_usb_state "$pack" "$name") || return 1
  if [[ -d $state/excluded && -f $active ]]; then
    path=$(mktemp "${CHA_LIST_RUN:-${CHA_ROOT:-}/run}/cha-usb-games.XXXXXX") || return 1
    if ! cha_usb_filter_catalogue "$pack" "$name" "$active" > "$path" ||
       [[ ! $(cha_core_games "$path") ]] || ! mount --bind "$path" "$active"; then
      rm -f -- "$path"
      return 1
    fi
  fi
  cha_usb_metadata "$pack" "$name" "$active"
)

cha_usb_merge_plan() (
  local pack=$1 name=$2 view=$3 key=${4:-} row rom art music source target path bytes=0 requested core
  local pending=$view/merge
  mkdir -p -- "$pending" || return 1
  : > "$pending/files"; : > "$pending/conflicts"; : > "$pending/rows"; : > "$pending/routes"; : > "$pending/included"
  local -A have=() queued=()
  while IFS=$'\t' read -r rom _; do have[${rom,,}]=1; done < <(cha_core_games "$pack/$name.txt")

  record_file() {
    local file=$1 relative=$2 destination=$pack/$2 size
    [[ -f $file ]] || return 0
    cha_usb_path "$pack" "$destination" || return 1
    if [[ -e $destination ]]; then
      if cmp -s -- "$file" "$destination"; then return 0; fi
      printf '%s\n' "$relative" >> "$pending/conflicts"
      return 2
    fi
    if [[ ${queued[${relative,,}]:-} ]]; then
      cmp -s -- "$file" "${queued[${relative,,}]}" && return 0
      return 1
    fi
    size=$(cha_usb_file_size "$file") || return 1
    bytes=$((bytes+size))
    queued[${relative,,}]=$file
    printf '%s\t%s\n' "$relative" "$file" >> "$pending/files"
  }
  while read -r _ _ _ _ art rom music _ _; do
    cha_game_archive_key "$rom" && [[ ! $key || $rom == "$key" ]] || continue
    if [[ ${have[${rom,,}]:-} ]]; then
      if ! cmp -s -- "$view/roms/$rom" "$pack/roms/$name/$rom"; then
        printf 'roms/%s/%s\n' "$name" "$rom" >> "$pending/conflicts"
      fi
      continue
    fi
    [[ -f $view/roms/$rom ]] || return 1
    if record_file "$view/roms/$rom" "roms/$name/$rom"; then :
    else [[ $? == 2 ]] && continue; return 1; fi
    printf '%s\n' "$rom" >> "$pending/included"
    for path in "games/$art" "sounds/$music" "sounds/music/set2/$music" "options/${rom%.*}.png" "options/large/${rom%.*}.png"; do
      [[ ${path##*/} =~ ^[A-Za-z0-9_.+-]+$ ]] || return 1
      if record_file "$view/$path" "assets/$path"; then :; else [[ $? == 2 ]] || return 1; fi
    done
  done < "$view/games.txt"
  if [[ -s $pending/included ]]; then
    # Include BIOS and device-library support archives exposed by the internal list.
    for source in "$view/roms/"*.zip; do
      [[ -f $source ]] || continue
      rom=${source##*/}
      if [[ $rom != neogeo.zip ]] &&
         { [[ $(readlink -- "$source") == "$view/base/roms/"* ]] ||
           awk -v k="$rom" '$6==k {found=1} END {exit !found}' "$view/games.txt"; }; then continue; fi
      if record_file "$source" "roms/$name/$rom"; then :; else [[ $? == 2 ]] || return 1; fi
    done
  fi
  awk 'FILENAME==ARGV[1] {include[$0]=1; next} $6 in include' "$pending/included" "$view/games.txt" > "$pending/rows"
  awk -F '\t' 'FILENAME==ARGV[1] {include[$0]=1; next} $1 in include {
    if ($2!="factory" && $2 !~ /:/) $2="device:" $2
    if ($2 ~ /^usb:/) sub(/^usb:/,"device:",$2)
    print $1 "\t" $2
  }' "$pending/included" "$view/cores.tsv" > "$pending/routes"
  awk -F '\t' 'FILENAME==ARGV[1] {include[$0]=1; next} $1 in include {
    print "M\tusb\tusb\t" $1 "\t" ($2==""?"-":$2) "\t" ($3==""?"-":$3)
  }' "$pending/included" "$view/metadata.tsv" > "$pending/metadata"
  printf '%s\n' "$bytes" > "$pending/bytes"
)

# Copy and verify all files before marking the transaction ready to publish.
cha_usb_prepare_merge() (
  local pack=$1 name=$2 view=$3 state stage relative source suffix previous digest
  cha_usb_writable "$pack" "$name" || return 1
  state=$(cha_usb_state "$pack" "$name") || return 1
  [[ ! -e $state/merge && ! -f $state/removed ]] || return 1
  cha_usb_room "$pack" "$(cat "$view/merge/bytes")" || return 4
  stage=$(mktemp -d "$state/.merge.XXXXXX") || return 1
  trap 'rm -rf -- "$stage"' EXIT
  mkdir -- "$stage/files" || return 1
  : > "$stage/hashes"
  while IFS=$'\t' read -r relative source; do
    cha_usb_path "$stage/files" "$stage/files/$relative" && mkdir -p -- "$stage/files/${relative%/*}" &&
      cha_usb_copy_verified "$source" "$stage/files/$relative" || return 1
    digest=$(sha256sum -- "$stage/files/$relative") || return 1
    printf '%s\t%s\n' "$relative" "${digest%% *}" >> "$stage/hashes" || return 1
  done < "$view/merge/files"
  : > "$stage/paths"
  cut -f1 "$view/merge/files" > "$stage/paths" || return 1
  for suffix in txt cores.tsv metadata.tsv; do
    previous=$pack/$name.$suffix
    [[ ! -L $previous ]] || return 1
    if [[ -f $previous ]]; then cp -- "$previous" "$stage/previous.$suffix" || return 1; fi
  done
  { [[ ! -f $stage/previous.txt ]] || awk '{sub(/\r$/,""); print}' "$stage/previous.txt"; cat "$view/merge/rows"; } > "$stage/next.txt" || return 1
  for suffix in cores.tsv metadata.tsv; do
    local append=$view/merge/metadata
    [[ $suffix != cores.tsv ]] || append=$view/merge/routes
    if [[ -f $stage/previous.$suffix ]]; then
      awk -F '\t' -v field="$([[ $suffix == cores.tsv ]] && printf 1 || printf 4)" '
        FILENAME==ARGV[1] {included[$0]=1; next}
        !($field in included) {sub(/\r$/,""); print}' "$view/merge/included" "$stage/previous.$suffix" > "$stage/next.$suffix" || return 1
    fi
    [[ ! -s $append ]] || cat "$append" >> "$stage/next.$suffix" || return 1
  done
  [[ -s $view/merge/rows ]] || return 0
  sync && [[ ! -e $state/merge && ! -L $state/merge ]] &&
    mv -- "$stage" "$state/merge" && sync
)

cha_usb_finish_merge() (
  local pack=$1 name=$2 state stage relative source target suffix
  cha_usb_writable "$pack" "$name" || return 1
  state=$(cha_usb_state "$pack" "$name") || return 1
  stage=$state/merge
  cha_usb_path "$state" "$stage" && [[ -f $stage/paths && ! -L $stage/paths ]] || return 1
  # An interrupted commit is safe to retry. A changed destination must be retained.
  for suffix in txt cores.tsv metadata.tsv; do
    target=$pack/$name.$suffix
    cha_usb_path "$pack" "$target" || return 1
    if [[ -e $target ]]; then
      cmp -s -- "$target" "$stage/previous.$suffix" ||
        cmp -s -- "$target" "$stage/next.$suffix" || return 3
    elif [[ -f $stage/previous.$suffix ]]; then return 3; fi
  done
  while IFS= read -r relative; do
    [[ $relative ]] || continue
    source=$stage/files/$relative; target=$pack/$relative
    cha_usb_path "$stage/files" "$source" && cha_usb_path "$pack" "$target" || return 1
    if [[ ! -f $source ]]; then
      local digest
      digest=$(sha256sum -- "$target") || return 1
      [[ ${digest%% *} == "$(awk -F '\t' -v p="$relative" '$1==p {print $2; exit}' "$stage/hashes")" ]] || return 3
      continue
    fi
    if [[ -e $target ]]; then cmp -s -- "$source" "$target" || return 3
    else
      mkdir -p -- "${target%/*}" && mv -n -- "$source" "$target" || return 1
      [[ ! -e $source ]] || return 3
    fi
  done < "$stage/paths"
  sync || return 1
  for suffix in cores.tsv metadata.tsv txt; do
    source=$stage/next.$suffix; target=$pack/$name.$suffix
    [[ ! -f $source ]] || cha_usb_copy_verified "$source" "$target" || return 1
  done
  # Publish catalogue last, then remove the marker atomically before clearing staging files.
  target=$(mktemp -d "$state/.merge-complete.XXXXXX") || return 1
  rmdir -- "$target" && mv -- "$stage" "$target" && sync &&
    rm -rf -- "$target"
)
