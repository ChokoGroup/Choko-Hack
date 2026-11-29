# Global and list defaults, plus the Helper's core installation tools.

cha_write_core_setting() (
  local file=$1 value=$2 directory=${1%/*} staged
  [[ ! -L $directory && ! -L $file && ( ! -e $file || -f $file ) ]] || return 1
  mkdir -p -- "$directory" || return 1
  staged=$(mktemp "$file.XXXXXX") || return 1
  trap 'rm -f -- "$staged"' EXIT
  printf '%s\n' "$value" > "$staged" && mv -f -- "$staged" "$file" && sync
)

cha_device_core_path() {
  local file=${CHA_ROOT:-}/.choko/core-overrides/device-default selected
  [[ -f $file && ! -L $file ]] || return 1
  IFS= read -r selected < "$file" && cha_core_resolve "$(cha_core_device_dir)" "$selected"
}

cha_bind_core() {
  local source=$1 slot=${CHA_ROOT:-}/usr/lib/libretro/fba_libretro.so
  [[ $source -ef $slot ]] || mount --bind "$source" "$slot"
}

cha_run_list_launcher() (
  local script=$1 root=${CHA_ROOT:-} adapted operation
  shift
  case $script in
    "$root"/mnt/*/usb_exec.sh|"$root"/.choko/usb_exec.sh)
      (($# > 0)) || exec "$script" "$@"
      operation=launch;;
    "$root"/mnt/*/games1S.sh) operation=install;;
    "$root"/mnt/*/games1I.sh)
      [[ ! -f ${script%/*}/patches/fba_libretro.so ]] || exec "$script" "$@"
      operation=core-manager;;
    *) exec "$script" "$@";;
  esac
  if [[ ! -s $root/usr/lib/libretro/fba_libretro.so ]]; then
    exec "$script" "$@"
  fi
  if [[ $operation == launch && $script == "$root"/mnt/* && $# == 1 &&
        ( -f ${script%/*}/games_all.txt || -f ${script%/*}/games1S.sh ) ]]; then
    cha_list_auto_fetch_media "${script%/*}" "$1"
    cha_list_add_new_roms "${script%/*}" "$1" ||
      printf 'Could not update the USB game catalogue.\n' >&2
  fi

  # Adapt known Automatic Lists missing-core checks in RAM, preserving $0
  # so its paths and catalogue still resolve relative to the original script.
  adapted=$(mktemp "$root/run/cha-list-launcher.XXXXXX") || return 1
  trap 'rm -f -- "$adapted"' EXIT
  if awk -v operation="$operation" '
    operation=="core-manager" && $0 == "if [ -f \"${_var_running_from_folder}/patches/fba_libretro.so\" ]" {
      $0 = "if [ -s \"$CHA_LIST_FALLBACK_CORE\" ]"
      manager_guard++
    }
    operation=="core-manager" && $0 == "  _array_cores_files=(\"${_var_running_from_folder}/patches/fba_libretro.so\")" {
      $0 = "  _array_cores_files=(\"$CHA_LIST_FALLBACK_CORE\")"
      manager_default++
    }
    operation=="core-manager" && /\|\| cp "\$\{_var_running_from_folder\}\/patches\/fba_libretro\.so" \/\.choko\/patches\/[[:space:]]*$/ {
      $0 = "            : # A list without a core override uses the built-in core."
      manager_copy++
    }
    operation=="launch" && index($0, "/patches/fba_libretro.so") && index($0, "is missing!") &&
        previous ~ /^[[:space:]]*else[[:space:]]*$/ {
      print "      elif [ -s \"$CHA_LIST_FALLBACK_CORE\" ]; then"
      print "        : # Keep the core already available on the CHA."
      matches++
    }
    operation=="install" && /^[[:space:]]*elif \[ ! -f \/\.choko\/patches\/fba_libretro\.so \][[:space:]]*$/ {
      $0 = "            elif [ ! -f /.choko/patches/fba_libretro.so ] &&\n" \
           "                 { [ -f \"${_var_running_from_folder}/patches/fba_libretro.so\" ] || [ ! -s \"$CHA_LIST_FALLBACK_CORE\" ]; }"
      matches++
    }
    operation=="install" && /; rm -rf \/\.choko\/patches; _var_last_command_exitcode=\$\?[[:space:]]*$/ {
      $0 = "        echo \"Keeping the shared CHA core library.\""
    }
    NR > 1 { print previous }
    operation=="install" && /^[[:space:]]*chmod 755 \/\.choko\/usb_exec\.sh[[:space:]]*$/ {
      print "            \"$CHA_LIST_INSTALL_ROOT/usr/bin/bash\" -c \047root=$1; export CHA_ROOT=\"$root\"; . \"$root/opt/capcom/choko-game-cores.lib.sh\"; . \"$root/opt/capcom/choko-core-library.lib.sh\"; cha_import_list_cores \"$2\" \"$3\"\047 cha-import \"$CHA_LIST_INSTALL_ROOT\" \"$_var_running_from_folder\" \"$_var_name_of_list\" || echo \"Some per-game core assignments could not be imported.\""
    }
    { previous = $0 }
    END {
      print previous
      if (operation=="core-manager") {
        if (manager_guard != 1 || manager_default != 1 || manager_copy != 1) exit 1
      } else if (matches != 1) exit 1
    }
  ' "$script" > "$adapted"; then
    if [[ $operation == core-manager ]]; then
      /bin/bash -n "$adapted" || { "$script" "$@"; return $?; }
      _var_running_with_bash=yes CHA_LIST_FALLBACK_CORE=$root/usr/lib/libretro/fba_libretro.so \
        /bin/bash -c 'script=$1; shift; . "$script"' "$script" "$adapted" "$@"
      return $?
    fi
    /bin/sh -n "$adapted" || { "$script" "$@"; return $?; }
    CHA_LIST_INSTALL_ROOT=$root CHA_LIST_FALLBACK_CORE=$root/usr/lib/libretro/fba_libretro.so \
      CHA_LIST_LAUNCHER=$adapted /bin/sh -c '
        assets=$CHA_LIST_INSTALL_ROOT/opt/capcom/assets
        link_assets() {
          local file target
          for file in "$1"/*; do
            [ -e "$file" ] || continue
            target=$2/${file##*/}
            if [ -d "$file" ] && [ ! -L "$file" ]; then
              [ ! -L "$target" ] || rm -f -- "$target" || return 1
              mkdir -p -- "$target" && link_assets "$file" "$target" || return 1
            elif [ ! -d "$target" ]; then
              ln -sfn -- "$file" "$target" || return 1
            fi
          done
        }
        mount() {
          local view banner
          if [ "$#" -eq 3 ] && [ "$1" = --bind ]; then
            case $3 in
              "$assets/options/options_reg.png"|"$assets/options/options_over.png")
                [ ! -s "$3" ] || return 0
                ;;
              "$assets/games"|"$assets/options"|"$assets/sounds")
                [ -d "$2" ] || return 0
                view=$(mktemp -d "${CHA_LIST_RUN:-$CHA_LIST_INSTALL_ROOT/run}/cha-list-assets.XXXXXX") || return 1
                # Keep the factory files reachable after the merged view is mounted.
                if (
                  mkdir -- "$view/base" "$view/merged" || exit 1
                  command mount --bind "$3" "$view/base" || exit 1
                  link_assets "$view/base" "$view/merged" || exit 1
                  link_assets "$2" "$view/merged" || exit 1
                  if [ "$3" = "$assets/options" ]; then
                    for banner in options_reg.png options_over.png; do
                      [ ! -s "$view/base/$banner" ] ||
                        ln -sfn -- "$view/base/$banner" "$view/merged/$banner" || exit 1
                    done
                  fi
                  command mount --bind "$view/merged" "$3"
                ); then
                  return 0
                fi
                if command umount "$view/base" 2>/dev/null || rmdir -- "$view/base" 2>/dev/null; then
                  rm -rf -- "$view"
                fi
                printf "Could not prepare shared carousel assets for %s.\n" "${3##*/}" >&2
                return 1
                ;;
            esac
          fi
          command mount "$@"
        }
        . "$CHA_LIST_LAUNCHER"
      ' "$script" "$@"
  else
    "$script" "$@"
  fi
)

cha_core_list_default_menu() {
  local file=${1%.cores.tsv}.default-core dir=$2 current=0 selection name i
  local -a labels=('Use Choko list default' 'Use device default') values=(choko device)
  if [[ $dir == "${CHA_ROOT:-}/mnt/"* ]]; then
    while IFS= read -r name; do labels+=("USB: $name"); values+=("usb:$name"); done < <(cha_core_installed "$dir")
  fi
  while IFS= read -r name; do labels+=("CHA: $name"); values+=("device:$name"); done < <(cha_core_installed "$(cha_core_device_dir)")
  selection=choko
  if [[ -f $file && ! -L $file ]]; then IFS= read -r selection < "$file" || :; fi
  for i in "${!values[@]}"; do
    if [[ ${values[i]} == "$selection" ]]; then current=$i; break; fi
  done
  CHA_PICK_PAGED=1 cha_pick "LIST DEFAULT CORE | Current: ${labels[current]}" "$current" "${labels[@]}" || return 0
  cha_write_core_setting "$file" "${values[CHA_PICK]}" || cha_message 'Could not save the list default.'
}

# Preserve the factory slot before a USB launcher adds its own bind over it.
cha_core_prepare_list_default() {
  local entry=$1 root=${CHA_ROOT:-} file saved selection
  [[ ${_cha_core_modes[$entry]:-standard} == standard && ${_cha_core_files[$entry]:-} ]] || return 1
  cha_core_preserve_factory "${_cha_core_files[$entry]}" || :
  file=${_cha_core_files[$entry]%.cores.tsv}.default-core
  [[ -f $file && ! -L $file ]] && IFS= read -r selection < "$file" || return 1
  case $selection in
    usb:*|device:*) cha_core_resolve "${_cha_core_dirs[$entry]}" "$selection"; return $?;;
    device) ;;
    *) return 1;;
  esac
  if cha_device_core_path; then return 0; fi
  saved=$(mktemp "${CHA_LIST_RUN:-$root/run}/cha-factory-core.XXXXXX") || return 1
  if ! mount --bind "$root/usr/lib/libretro/fba_libretro.so" "$saved"; then
    rm -f -- "$saved"
    return 1
  fi
  printf '%s\n' "$saved"
}

cha_core_release_list_default() {
  case $1 in
    "${CHA_LIST_RUN:-${CHA_ROOT:-}/run}/cha-factory-core."*) umount "$1" && rm -f -- "$1";;
  esac
}

cha_default_core_menu() {
  local dir file current name row=0 i
  local -a installed=()
  dir=$(cha_core_device_dir)
  file=${CHA_ROOT:-}/.choko/core-overrides/device-default
  while IFS= read -r name; do installed+=("$name"); done < <(cha_core_installed "$dir")
  current=$(cha_device_core_path) || current=
  for ((i=0;i<${#installed[@]};i++)); do
    if [[ $dir/${installed[i]} == "$current" ]]; then row=$((i+1)); break; fi
  done
  cha_pick 'DEVICE DEFAULT CORE' "$row" 'Built-in core' "${installed[@]}" || return 0
  name=factory
  if ((CHA_PICK)); then name=${installed[CHA_PICK-1]}; fi
  cha_write_core_setting "$file" "$name" || cha_message 'Could not save the device default.'
}

cha_core_publish() (
  local source=$1 dir=$2 name=$3 target checksum staged
  [[ ! -L $dir ]] && cha_core_filename "$name" && mkdir -p -- "$dir" || return 1
  target=$dir/$name
  if [[ -e $target || -L $target ]]; then
    [[ -f $target && ! -L $target ]] || return 1
    if cmp -s "$source" "$target"; then printf '%s\n' "$name"; return 0; fi
    checksum=$(sha256sum "$source") || return 1
    name=${name:0:140}; name=${name%.so}-${checksum:0:12}.so
    target=$dir/$name
    if [[ -e $target || -L $target ]]; then
      [[ -f $target && ! -L $target ]] && cmp -s "$source" "$target" || return 1
      printf '%s\n' "$name"; return 0
    fi
  fi
  staged=$(mktemp "$dir/.cha-core.XXXXXX") || return 1
  trap 'rm -f -- "$staged"' EXIT
  cp -- "$source" "$staged" && cmp -s "$source" "$staged" &&
    mv -n -- "$staged" "$target" && cmp -s "$source" "$target" && sync || return 1
  printf '%s\n' "$name"
)

cha_core_replace_usb() (
  local source=$1 name=$2 expected=$3 incoming=$4 dir target old work step restored
  dir=$(cha_core_device_dir) || return 1
  target=$dir/$name
  cha_core_filename "$name" && [[ -d $dir && ! -L $dir && -f $target && ! -L $target ]] || return 1
  cha_core_is_arm_library "$source" && cha_core_available "$source" || return 1
  old=$(sha256sum -- "$target") || return 1
  [[ ${old%% *} == "$expected" && $expected != 8c319ed07e4b0cf234ad34f63522a43312b97338c7cf307426f9c1208e4fcc31 ]] || return 1
  work=$(mktemp -d "$dir/.cha-overwrite.XXXXXX") || return 1
  step=$work/incoming
  trap 'rm -f -- "$step" "$work/previous"; rmdir -- "$work"' EXIT
  # A temporary hard link allows verification and rollback without copying the old core.
  ln -- "$target" "$work/previous" &&
    cp -- "$source" "$step" && cmp -s -- "$source" "$step" || return 1
  old=$(sha256sum -- "$work/previous") && restored=$(sha256sum -- "$step") || return 1
  [[ ${old%% *} == "$expected" && ${restored%% *} == "$incoming" ]] || return 1
  sync
  [[ ! -L $target && $target -ef $work/previous ]] && mv -fT -- "$step" "$target" || return 1
  sync
  restored=$(sha256sum -- "$target") || restored=
  if [[ ${restored%% *} != "$incoming" ]]; then
    if ! mv -fT -- "$work/previous" "$target" || ! sync; then
      trap - EXIT
      return 2
    fi
    return 1
  fi
)

cha_core_copy_usb_menu() {
  local source=$1 name=$2 dir target saved old incoming renamed heading
  local -a actions=('Cancel')
  dir=$(cha_core_device_dir) || return 1
  target=$dir/$name
  if ! cha_core_is_arm_library "$source" || ! cha_core_available "$source"; then
    cha_message 'This file is not a compatible 32-bit ARM libretro core.'
    return 0
  fi
  if [[ ! -e $target && ! -L $target ]]; then
    if saved=$(cha_core_publish "$source" "$dir" "$name"); then cha_message "Installed $saved."
    else cha_message 'Could not copy the core to internal storage.'; fi
    return 0
  fi
  if [[ -f $target && ! -L $target ]] && cmp -s -- "$source" "$target"; then
    cha_message "$name is already installed."
    return 0
  fi
  old=
  if [[ -f $target && ! -L $target && ! -L $dir ]]; then old=$(sha256sum -- "$target") || old=; fi
  old=${old%% *}
  if [[ $old && $old != 8c319ed07e4b0cf234ad34f63522a43312b97338c7cf307426f9c1208e4fcc31 ]]; then
    actions+=('Overwrite')
  fi
  actions+=('Rename')
  cha_pick "$name already exists" 0 "${actions[@]}" || return 0
  case ${actions[CHA_PICK]} in
    Overwrite)
      incoming=$(sha256sum -- "$source") || { cha_message 'Could not verify the USB core.'; return 0; }
      heading='OVERWRITE CORE | Existing assignments will use the new version'
      if [[ $(cha_device_core_path) == "$target" ]]; then heading='OVERWRITE DEVICE DEFAULT | It will use the new version'; fi
      cha_pick "$heading" 0 \
        'Cancel' 'Overwrite and keep assignments' || return 0
      ((CHA_PICK==1)) || return 0
      if cha_core_replace_usb "$source" "$name" "$old" "${incoming%% *}"; then
        cha_message "Updated $name."
      else
        cha_message 'Could not verify the core replacement. Check internal storage before retrying.'
      fi;;
    Rename)
      renamed=${name%.so}
      cha_library_enter_name 'NEW CORE NAME' "${renamed:0:40} new" || return 0
      renamed=${CHA_LIBRARY_NAME%.so}.so
      if [[ -e $dir/$renamed || -L $dir/$renamed ]]; then
        cha_message 'That filename is already in use.'
      elif saved=$(cha_core_publish "$source" "$dir" "$renamed"); then
        cha_message "Installed $saved."
      else cha_message 'Could not save the renamed core.'; fi;;
  esac
}

cha_core_remove_menu() (
  local ROOT=${CHA_ROOT:-} B=${CHA_ROOT:-}/.choko/busybox
  local CORE=.choko/patches STATE=.choko/game-library/catalogue.tsv ROUTES=.choko/core-overrides/main.tsv
  local CORE_WORK CORE_SCAN_USB=1 core record first second third size blocked outcome
  local -a cores=() dependencies=() actions=()
  [[ -r $ROOT/opt/capcom/core-maintenance.sh && -x $B ]] ||
    { cha_message 'Core removal is unavailable on this installation.'; return 0; }
  CORE_WORK=$(mktemp -d "$ROOT/run/cha-core-removal.XXXXXX") || { cha_message 'Could not prepare core removal.'; return 0; }
  trap 'rm -f -- "$CORE_WORK"/{core-files,core-files-sorted,core-changes,current-core-plan,approved,catalogue.tsv,catalogue.tsv.new,main.tsv,main.tsv.new}; rmdir -- "$CORE_WORK"' EXIT
  regular() { [[ -f $ROOT/$1 && $(readlink -f -- "$ROOT/$1") == "$ROOT/$1" ]]; }
  safe_dir() { [[ -d $ROOT/$1 && $(readlink -f -- "$ROOT/$1") == "$ROOT/$1" ]]; }
  file_size() { wc -c < "$1" | awk '{print $1}'; }
  hash_file() { local digest; regular "$1" && digest=$(sha256sum -- "$ROOT/$1") && printf '%s\n' "${digest%% *}"; }
  fail() { printf '%s\n' "$1"; exit 1; }
  . "$ROOT/opt/capcom/core-maintenance.sh"
  while IFS= read -r core; do
    core_cleanup_identity "$core" >/dev/null && cores+=("$core")
  done < <(cha_core_installed "$ROOT/$CORE")
  (("${#cores[@]}")) || { cha_message 'No optional cores are available for removal.'; return 0; }
  CHA_PICK_PAGED=1 cha_pick 'REMOVE INSTALLED CORE' 0 "${cores[@]}" || return 0
  core=${cores[CHA_PICK]}
  core_cleanup_plan "$core" > "$CORE_WORK/approved" ||
    { cha_message 'Could not verify this core or its dependencies.'; return 0; }
  blocked=0; size=0
  while IFS=$'\t' read -r record first second third; do
    case $record in
      H) size=$second;;
      L) dependencies+=("$first (list default) -> $second");;
      G) dependencies+=("$first / $second -> $third");;
      B) blocked=1; dependencies+=("Manual dependency: $first");;
    esac
  done < "$CORE_WORK/approved"
  actions=('Cancel')
  if ((blocked == 0)); then
    if (("${#dependencies[@]}")); then actions+=('Remove and use defaults'); else actions+=('Remove core'); fi
  fi
  if (("${#dependencies[@]}")); then actions+=('View dependencies'); fi
  while cha_pick "$core | $((size / 1024)) KiB" 0 "${actions[@]}"; do
    case ${actions[CHA_PICK]} in
      Cancel) return 0;;
      'View dependencies')
        CHA_PICK_PAGED=1 cha_pick 'DEPENDENCIES AND FALLBACKS' 0 "${dependencies[@]}" || :;;
      'Remove core'|'Remove and use defaults')
        if (("${#dependencies[@]}")); then
          cha_pick 'REMOVE CORE | Affected games may stop launching' 0 'Cancel' 'Remove and use defaults' || return 0
          ((CHA_PICK == 1)) || return 0
        fi
        printf '\033[H\033[2J\n  Removing %s...\n' "$core"
        if outcome=$(core_cleanup_apply "$core" "$CORE_WORK/approved" &&
          core_cleanup_verify "$core"); then
          cha_message "Removed $core."
        else cha_message "${outcome:-Core removal did not complete.}"; fi
        return 0;;
    esac
  done
)

cha_import_list_cores() (
  local pack=$1 list=$2 root=${CHA_ROOT:-} target stage dir name ref rom saved failed=0
  local -A imported=()
  [[ $pack == "$root"/mnt/* && $list && $list != */* && $list != . && $list != .. ]] || return 1
  target=$root/.choko/$list.cores.tsv
  [[ -f $target && ! -L $target ]] || return 0
  dir=$(cha_core_device_dir)
  stage=$(mktemp "$target.XXXXXX") || return 1
  trap 'rm -f -- "$stage"' EXIT
  while IFS=$'\t' read -r rom ref; do
    case $ref in
      factory|device:*) ;;
      *)
        name=${ref#usb:}
        if [[ ! ${imported[$name]+set} ]]; then
          saved=
          if cha_core_is_arm_library "$pack/patches/$name" && cha_core_available "$pack/patches/$name"; then
            saved=$(cha_core_publish "$pack/patches/$name" "$dir" "$name") || saved=
          fi
          imported[$name]=$saved
        fi
        if [[ ${imported[$name]} ]]; then
          ref=device:${imported[$name]}
        else
          failed=1
          ref=usb:$name
        fi;;
    esac
    printf '%s\t%s\n' "$rom" "$ref"
  done < <(cha_core_read "$target") > "$stage"
  mv -f -- "$stage" "$target" && sync || return 1
  return "$failed"
)

cha_core_download() (
  local dir=$1 root=${CHA_ROOT:-} scratch free_kib
  local url=https://github.com/ChokoGroup/FBNeo/releases/download/fbneo-2026-11-20/fbneo_libretro.zip
  local name=fbneo_libretro.2026-11-20.so
  local zip_sha=cb5e9afe8a84c0da9a92ae3c164569ea2ee4e25a07394f1a72fd5fc64209deb5
  local core_sha=87553a13ef2e94778ae400872d41b728d8f4eda479ba3361e41bdaa2567f3fc0
  [[ ! -L $dir ]] && mkdir -p -- "$dir" || return 1
  # The archive, its extracted core, and the atomic install copy share this volume.
  free_kib=$(df -Pk "$dir" | awk 'END {print $4}') || return 1
  [[ $free_kib =~ ^[0-9]+$ ]] && ((free_kib >= (22822051 + 2*72579896 + 1023)/1024 + 16)) || return 1
  scratch=$(mktemp -d "$dir/.cha-download.XXXXXX") || return 1
  trap 'rm -f -- "$scratch/core.zip" "$scratch/$name"; rmdir -- "$scratch"' EXIT
  (ulimit -f 25000 && "$root/.choko/busybox" timeout 180 "$root/.choko/busybox" wget -q -O "$scratch/core.zip" "$url") &&
    printf '%s  %s\n' "$zip_sha" "$scratch/core.zip" | sha256sum -c - >/dev/null || return 1
  "$root/.choko/busybox" unzip -p "$scratch/core.zip" "$name" > "$scratch/$name" &&
    printf '%s  %s\n' "$core_sha" "$scratch/$name" | sha256sum -c - >/dev/null &&
    cha_core_available "$scratch/$name" || return 1
  cha_core_publish "$scratch/$name" "$dir" "$name"
)

cha_core_usb_directory() {
  local path
  local -a paths=() names=()
  cha_build_lists >/dev/null
  while IFS= read -r path; do
    path=${path%/*}
    paths+=("$path/patches"); names+=("${path##*/}")
  done < <(cha_usb_tool_paths "${CHA_ROOT:-}/mnt" games1I.sh 'Core Manager for games lists')
  ((${#paths[@]})) || return 1
  CHA_CORE_USB_DIR=${paths[0]}
  if ((${#paths[@]} > 1)); then
    cha_pick 'USB AUTOMATIC LISTS PACK' 0 "${names[@]}" || return 1
    CHA_CORE_USB_DIR=${paths[CHA_PICK]}
  fi
}

cha_core_pack_markers() {
  [[ -d $1/default && ! -L $1/default ]] || return 0
  find "$1/default" -maxdepth 1 -type f -name '*.core.conf' -print
}

cha_core_set_pack_default() {
  local dir=$1 name=$2 marker current
  [[ ! -L $dir && ! -L $dir/default ]] || return 1
  [[ -d $dir ]] || { [[ ! $name && ! -e $dir ]]; return $?; }
  marker=
  if [[ $name ]]; then
    cha_core_filename "$name" && cha_core_available "$dir/$name" || return 1
    marker=$dir/default/$name.core.conf
    cha_write_core_setting "$marker" '' || return 1
  fi
  while IFS= read -r current; do
    [[ $current == "$marker" ]] || rm -f -- "$current" || return 1
  done < <(cha_core_pack_markers "$dir")
  sync
}

cha_core_is_arm_library() {
  local header
  header=$(od -An -v -tx1 -N20 "$1" | tr -d '[:space:]') || return 1
  # 32-bit little-endian ELF shared object for ARM.
  [[ ${#header} == 40 && $header == 7f454c46010101*03002800 ]]
}

cha_core_build_cps3() (
  local root=${CHA_ROOT:-} work name=cps3-libretro.57f8015-nvram.so
  work=$(mktemp -d "$root/run/cha-cps3-result.XXXXXX") || return 1
  trap 'rm -f -- "$work/$name"; rmdir -- "$work"' EXIT
  "$root/opt/capcom/cps3-builder/build-on-cha.sh" "$work/$name" &&
    cha_core_is_arm_library "$work/$name" && cha_core_available "$work/$name" &&
    cha_core_publish "$work/$name" "$1" "$name"
)

cha_core_build_snes() (
  set -o pipefail
  local root=${CHA_ROOT:-} dir=$1 info work hash name notes saved
  info=$dir/.build-info
  [[ ! -L $dir && ! -L $info ]] && mkdir -p -- "$info" || return 1
  work=$(mktemp -d "$info/snes-build.XXXXXX") || return 1
  trap 'rm -f -- "$work/snes9x2005-cha.so"' EXIT
  printf '  Build log: %s/BUILD.log\n' "$work" >&2
  if ! "$root/opt/capcom/snes-builder/build-on-cha.sh" "$work" 2>&1 | tee "$work/BUILD.log" >&2; then
    printf '  SNES build failed. See %s/BUILD.log.\n' "$work" >&2
    return 1
  fi
  local core=$work/snes9x2005-cha.so
  cha_core_is_arm_library "$core" && cha_core_available "$core" || return 1
  hash=$(sha256sum "$core") || return 1
  name=snes9x2005-cha-a79dfe9-${hash:0:12}.so
  notes=$info/$name
  [[ ! -L $notes ]] && mkdir -p -- "$notes" || return 1
  local file
  for file in "$work/"*; do
    [[ $file != "$core" ]] || continue
    [[ ! -L $notes/${file##*/} ]] && cp -- "$file" "$notes/" || return 1
  done
  saved=$(cha_core_publish "$core" "$dir" "$name") || return 1
  [[ $saved == "$name" ]] || return 1
  rm -f -- "$work/"* && rmdir -- "$work"
  printf '%s\n' "$saved"
)

cha_core_wifi_configured() {
  local root=${CHA_ROOT:-}
  grep -Eq '^[[:space:]]*network[[:space:]]*=[[:space:]]*\{' "$root/etc/wpa_supplicant.conf" 2>/dev/null
}

cha_core_require_wifi() {
  if ! cha_core_wifi_configured; then
    if cha_pick 'SET UP WI-FI' 0 'Back' 'Open Capcom Home Arcade Wi-Fi setup' && ((CHA_PICK == 1)); then
      cha_message 'In the carousel, open Settings, then Wi-Fi Settings. Connect to your network, then return to the Helper and retry.'
      cha_set_enabled wifi on || return 1
      return 47
    fi
    return 1
  fi
  if ! cha_enabled wifi; then
    cha_message 'Turn on Wi-Fi in Settings to download a core.'
    return 1
  fi
}

cha_download_network_ready() {
  iw dev wlan0 link 2>/dev/null | grep -q '^[[:space:]]*Connected to ' &&
    ip -4 addr show dev wlan0 2>/dev/null | grep -Eq '^[[:space:]]*inet ([0-9]+\.){3}[0-9]+/'
}

cha_download_connect() {
  local root=${CHA_ROOT:-} attempt timeout=${1:-40} checks=${2:-10}
  CHA_DOWNLOAD_ERROR='Could not connect to Wi-Fi from the Helper.'
  if cha_download_network_ready && [[ $(date +%s) -ge 1600000000 ]]; then
    return 0
  fi
  printf '\033[H\033[2J\n  Connecting to Wi-Fi and setting the clock...\n'
  CHA_NO_CLOCK_SYNC=0 "$root/.choko/busybox" timeout "$timeout" "$root/etc/init.d/S40network" start >/dev/null 2>&1 || :
  for ((attempt=0;attempt<checks;attempt++)); do
    cha_download_network_ready && break
    sleep 1
  done
  cha_download_network_ready || return 1
  if [[ $(date +%s) -lt 1600000000 ]]; then
    CHA_DOWNLOAD_ERROR='Wi-Fi is connected, but the clock could not sync. Downloads need the correct date.'
    return 1
  fi
}

cha_usb_has_raw_snes() {
  local file
  while IFS= read -r -d '' file; do
    cha_snes_rom_key "${file##*/}" && return 0
  done < <(find "$1" -mindepth 1 -maxdepth 1 -type f \( -iname '*.sfc' -o -iname '*.smc' \) -print0 2>/dev/null)
  return 1
}

cha_list_rom_keys() {
  local rom key extra="${1%/roms/*}/${1##*/}.support-roms.txt"
  local -A support=()
  if [[ -f $extra && ! -L $extra ]]; then
    while IFS= read -r key; do
      cha_core_key "$key" && support[${key,,}]=1
    done < "$extra"
  fi
  while IFS= read -r -d '' rom; do
    key=${rom#"$1/"}
    [[ ! ${support[${key,,}]:-} ]] || continue
    if [[ ${key,,} == *.sfc || ${key,,} == *.smc ]]; then
      cha_snes_rom_key "$key" && printf '%s\n' "$key"
      continue
    fi
    case ${key,,} in
      neogeo.zip|neocdz.zip|decocass.zip|isgsm.zip|midssio.zip|pgm.zip|skns.zip|ym2608.zip|cchip.zip|bubsys.zip|namcoc6[89].zip|namcoc70.zip|namcoc75.zip|coleco.zip|fdsbios.zip|msx.zip|ngp.zip|spec128.zip|channelf.zip) continue;;
    esac
    [[ $key != *[[:space:]]* ]] && printf '%s\n' "$key"
  done < <(find "$1" -mindepth 1 -maxdepth 2 -type f \( -iname '*.zip' -o -iname '*.sfc' -o -iname '*.smc' \) -print0)
}

cha_list_new_rom_keys() {
  local catalogue=$1/$2.txt
  [[ -f $catalogue ]] || catalogue=/dev/null
  cha_list_rom_keys "$1/roms/$2" | awk '
    FILENAME==ARGV[1] {if (NF >= 9) seen[tolower($6)]=1; next}
    !seen[tolower($0)]++ {print}
  ' "$catalogue" -
}

cha_list_add_new_roms() (
  local pack=$1 list=$2 catalogue input db stage
  [[ $list && $list != */* && $list != . && $list != .. ]] || return 1
  catalogue=$pack/$list.txt
  db=$pack/games_all.txt
  [[ -d $pack/roms/$list ]] || return 0
  [[ ! -L $catalogue ]] || return 1
  input=$catalogue
  if [[ ! -f $catalogue ]]; then
    cha_usb_has_raw_snes "$pack/roms/$list" || return 0
    input=/dev/null
  fi
  if [[ ! -f $db || -L $db ]]; then
    cha_usb_has_raw_snes "$pack/roms/$list" || return 0
    db=/dev/null
  fi
  stage=$(mktemp "$catalogue.XXXXXX") || return 1
  trap 'rm -f -- "$stage"' EXIT
  cha_list_generate_catalogue "$pack/roms/$list" "$input" "$db" > "$stage" || return 1
  if ! cmp -s "$catalogue" "$stage"; then mv -f -- "$stage" "$catalogue" && sync; fi
)

cha_list_generate_catalogue() {
  cha_list_rom_keys "$1" |
    LC_ALL=C sort -f | awk '
      FILENAME==ARGV[1] { if (NF >= 9) seen[tolower($6)]=1; print; next }
      FILENAME==ARGV[2] { if (NF >= 9 && ! (tolower($6) in rows)) rows[tolower($6)]=$0; next }
      !seen[tolower($0)]++ {
        rom=$0; stem=rom; sub(/\.[^.]+$/, "", stem)
        if (tolower(rom) in rows) {
          line=rows[tolower(rom)]
          split(line, fields, /[ \t]+/)
          if (fields[6] == rom) print line
          else {
            $0=line; $6=rom; print
          }
        } else {
          title=stem; sub(/^.*\//, "", stem)
          if (tolower(rom) ~ /[.](sfc|smc)$/) gsub(/_/, " ", title)
          print "A 0 B 0000 " stem ".png " rom " " stem ".ogg 0 " title
        }
      }' "$2" "$3" -
}

# Resolve the core used by the normal Automatic Lists launcher.
cha_core_usb_choko_path() {
  local dir=$1 list=$2 folder marker name
  for folder in "$dir/$list" "$dir/default"; do
    [[ -d $folder && ! -L $folder ]] || continue
    marker=$(find "$folder" -maxdepth 1 -type f -name '*.core.conf' -print | LC_ALL=C sort | tail -n 1)
    name=${marker##*/}; name=${name%.core.conf}
    if [[ $name ]] && cha_core_available "$dir/$name"; then printf '%s\n' "$dir/$name"; return 0; fi
    if cha_core_available "$folder/fba_libretro.so"; then printf '%s\n' "$folder/fba_libretro.so"; return 0; fi
  done
  cha_core_available "$dir/fba_libretro.so" && printf '%s\n' "$dir/fba_libretro.so"
}

cha_list_media_download() (
  local path=$1 destination=$2 blocks=$3 root=${CHA_ROOT:-} base limit
  local revision=938e932d5fe28a1befc545bc9ec49d9a1d7e901d
  local repo=ChokoGroup/Choko-Hack-Automatic-Lists directory=CHA%20Choko%20Games%20Lists
  ulimit -f "$blocks" || return 1
  for base in "https://raw.githubusercontent.com/$repo/$revision/$directory" \
              "https://cdn.jsdelivr.net/gh/$repo@$revision/$directory"; do
    limit=$(cha_list_media_timeout) || return 1
    "$root/.choko/busybox" timeout "$limit" "$root/.choko/busybox" wget -O "$destination" "$base/$path" && return 0
  done
  base="https://api.github.com/repos/$repo/contents/$directory"
  limit=$(cha_list_media_timeout) || return 1
  "$root/.choko/busybox" timeout "$limit" "$root/.choko/busybox" wget \
    --header 'Accept: application/vnd.github.raw+json' -O "$destination" "$base/$path?ref=$revision"
)

cha_list_media_timeout() {
  local remaining=$((${CHA_MEDIA_DEADLINE:-SECONDS+15}-SECONDS))
  ((remaining > 0)) || return 1
  if ((remaining > 15)); then remaining=15; fi
  printf '%s\n' "$remaining"
}

cha_list_media_fetch() (
  local path=$1 type=$2 pack=$3 target staged magic
  [[ $path =~ ^([a-zA-Z0-9_-]+/)*[a-zA-Z0-9_.+-]+\.$type$ && /$path/ != *'/../'* ]] || return 1
  target=$pack/$path
  [[ ! -e $target && ! -L $target ]] || return 1
  mkdir -p -- "${target%/*}" || return 1
  staged=$(mktemp "$target.XXXXXX") || return 1
  trap 'rm -f -- "$staged"' EXIT
  cha_list_media_download "$path" "$staged" 8192 ||
    { printf 'Download failed: %s\n' "$path" >&2; return 1; }
  magic=$(od -An -v -tx1 -N8 "$staged" | tr -d '[:space:]')
  case "$type:$magic" in png:89504e470d0a1a0a|ogg:4f67675300*) ;; *) return 1;; esac
  mv -n -- "$staged" "$target" && [[ ! -e $staged ]]
)

cha_list_missing_controls() {
  local pack=$1 stem=${2%.*} root=${CHA_ROOT:-} path
  local index=$root/opt/capcom/cha-control-diagrams.txt
  [[ -s $index && $stem =~ ^[a-zA-Z0-9_-]+$ ]] || return 0
  for path in "assets/options/$stem.png" "assets/options/large/$stem.png"; do
    [[ ! -e $pack/$path && ! -L $pack/$path && ! -s $root/opt/capcom/$path ]] || continue
    if grep -Fxq -- "$path" "$index"; then printf '%s\n' "$path"; fi
  done
  return 0
}

cha_list_media_exists() {
  local pack=$1 path=$2
  [[ $path =~ ^([a-zA-Z0-9_-]+/)*[a-zA-Z0-9_.+-]+$ && /$path/ != *'/../'* ]] || return 1
  [[ -s $pack/$path || -s ${CHA_ROOT:-}/opt/capcom/$path ]]
}

cha_list_catalogue_media() {
  awk -v rom="$2" 'tolower($6)==tolower(rom) {
    art=$5; music=$7
    for (i=1; i<=8; i++) sub(/^[^ \t]+[ \t]+/, "")
    sub(/\r$/, ""); gsub(/\t/, " ")
    print art "\t" music "\t" $0; exit
  }' "$1"
}

cha_list_fetch_media() (
  local pack=$1 list=$2 root=${CHA_ROOT:-} db work key art music saved=0 missing=0
  local current_art current_music catalogue staged found music_choice path
  local title database_title expected_art expected_music kind
  local -a keys
  local -A titles=()
  shift 2
  if (($#)); then keys=("$@"); else mapfile -t keys < <(cha_list_rom_keys "$pack/roms/$list"); fi
  db=$pack/games_all.txt
  catalogue=$pack/$list.txt
  work=$(mktemp -d "$root/run/cha-list-media.XXXXXX") || return 1
  staged=
  trap 'rm -f -- "$work/database" "$work/changes" "$work/missing"; if [[ $staged ]]; then rm -f -- "$staged"; fi; rmdir "$work"' EXIT
  if [[ ! -s $db ]]; then
    staged=$(mktemp "$db.XXXXXX") || return 1
    cha_list_media_download games_all.txt "$work/database" 2048 &&
      printf '%s  %s\n' d9ffc9e7cb73fbc7696e79873d4a1ab037c2410fd96c28733ff4a916b6b3b715 "$work/database" | sha256sum -c - >/dev/null &&
      cp -- "$work/database" "$staged" && mv -n -- "$staged" "$db" &&
      cmp -s "$work/database" "$db" || return 1
    rm -f -- "$staged"
    staged=
  fi
  cha_list_add_new_roms "$pack" "$list" || return 1
  : > "$work/changes"
  : > "$work/missing"
  for key in "${keys[@]}"; do
    printf '  %s\n' "$key" >&2
    database_title=
    if ! IFS=$'\t' read -r art music database_title < <(cha_list_catalogue_media "$db" "$key"); then
      printf 'No database match: %s\n' "$key" >&2
      art=${key%.*}.png music=${key%.*}.ogg
    fi
    expected_art=$art expected_music=$music
    current_art= current_music= title=
    if [[ -s $catalogue ]]; then
      IFS=$'\t' read -r current_art current_music title < <(cha_list_catalogue_media "$catalogue" "$key") || :
    fi
    titles[$key]=${title:-${database_title:-${key%.*}}}
    if [[ $current_art =~ ^game[0-9]+\.png$ ]]; then current_art=; fi
    if [[ $current_art ]] && cha_list_media_exists "$pack" "assets/games/$current_art"; then
      art=$current_art
    elif cha_list_media_exists "$pack" "assets/games/${key%.*}.png"; then
      art=${key%.*}.png
    elif ! cha_list_media_exists "$pack" "assets/games/$art"; then
      if [[ $database_title ]] && cha_list_media_fetch "assets/games/$art" png "$pack"; then
        saved=$((saved+1))
      else
        art=
        printf '%s\t%s\tArtwork\tassets/games/%s\n' "${titles[$key]}" "$key" "$expected_art" >> "$work/missing"
      fi
    fi
    found=
    for music_choice in "$current_music" "${key%.*}.ogg" "$music"; do
      if [[ $music_choice ]] && { cha_list_media_exists "$pack" "assets/sounds/$music_choice" ||
          cha_list_media_exists "$pack" "assets/sounds/music/set2/$music_choice"; }; then
        found=$music_choice; break
      fi
    done
    if [[ $found ]]; then
      music=$found
    elif [[ $database_title ]] && { cha_list_media_fetch "assets/sounds/music/set2/$music" ogg "$pack" ||
         cha_list_media_fetch "assets/sounds/$music" ogg "$pack"; }; then
      saved=$((saved+1))
    else
      music=
      printf '%s\t%s\tMusic\tassets/sounds/music/set2/%s\n' "${titles[$key]}" "$key" "$expected_music" >> "$work/missing"
    fi
    [[ $art && $music ]] || missing=$((missing+1))
    printf '%s\t%s\t%s\n' "$key" "$art" "$music" >> "$work/changes"
  done
  # Finish the carousel artwork and music first within the boot download budget.
  for key in "${keys[@]}"; do
    while IFS= read -r path; do
      if cha_list_media_fetch "$path" png "$pack"; then
        saved=$((saved+1))
      else
        kind='Control diagram'
        if [[ $path == assets/options/large/* ]]; then kind='Large control diagram'; fi
        printf '%s\t%s\t%s\t%s\n' "${titles[$key]}" "$key" "$kind" "$path" >> "$work/missing"
      fi
    done < <(cha_list_missing_controls "$pack" "$key")
  done
  if [[ -f $catalogue && ! -L $catalogue && -s $work/changes ]]; then
    staged=$(mktemp "$catalogue.XXXXXX") || return 1
    awk 'FILENAME==ARGV[1] {split($0,row,"\t"); art[tolower(row[1])]=row[2]; music[tolower(row[1])]=row[3]; next}
        { rom=tolower($6); if (art[rom]!="" && $5!=art[rom]) $5=art[rom];
          if (music[rom]!="" && $7!=music[rom]) $7=music[rom]; print }
    ' "$work/changes" "$catalogue" > "$staged" && mv -f -- "$staged" "$catalogue" || return 1
    staged=
  fi
  sync
  printf 'Downloaded %s files. Games still missing artwork or music: %s.\n' "$saved" "$missing"
  cat "$work/missing"
)

cha_list_auto_fetch_media() (
  local pack=$1 list=$2 key stem art music controls result db=$1/games_all.txt
  local -a pending=()
  [[ $list && $list != */* && $list != . && $list != .. && -d $pack/roms/$list && -w $pack ]] || return 0
  cha_enabled wifi && cha_core_wifi_configured || return 0
  while IFS= read -r key; do
    stem=${key%.*}
    art=$stem.png music=$stem.ogg
    controls=$(cha_list_missing_controls "$pack" "$key")
    if [[ -s $db ]]; then
      if ! IFS=$'\t' read -r art music < <(awk -v rom="$key" 'tolower($6)==tolower(rom) {print $5 "\t" $7; exit}' "$db"); then
        if [[ $controls ]]; then pending+=("$key"); fi
        continue
      fi
    fi
    if [[ ! $controls && ( -s $pack/assets/games/$stem.png || -s $pack/assets/games/$art ) &&
          ( -s $pack/assets/sounds/$stem.ogg || -s $pack/assets/sounds/music/set2/$stem.ogg ||
            -s $pack/assets/sounds/$music || -s $pack/assets/sounds/music/set2/$music ) ]]; then
      continue
    fi
    pending+=("$key")
  done < <(cha_list_new_rom_keys "$pack" "$list")
  ((${#pending[@]})) || return 0
  cha_download_connect 15 3 || return 0
  printf '\n  Fetching missing game media for %s...\n' "$list"
  if result=$(CHA_MEDIA_DEADLINE=$((SECONDS+25)) cha_list_fetch_media "$pack" "$list" "${pending[@]}" 2>/dev/null); then
    printf '%s\n' "${result%%$'\n'*}"
  else
    printf '  You can retry from Fetch missing game media in the Helper.\n'
  fi
)

cha_list_media_menu() {
  local root=${CHA_ROOT:-} path pack list result log summary title rom kind row=0
  local -a paths=() labels=() details=()
  cha_build_lists
  while IFS= read -r path; do
    pack=${path%/roms/*}
    [[ -f $pack/usb_exec.sh ]] || continue
    paths+=("$path"); labels+=("(USB) ${path##*/}")
  done < <(find "$root/mnt" -mindepth 3 -maxdepth 3 -type d -path '*/roms/*' 2>/dev/null | LC_ALL=C sort)
  (("${#paths[@]}")) || { cha_message 'Connect a USB Automatic Lists pack with a ROM list.'; return 0; }
  cha_pick 'FETCH MISSING GAME MEDIA' 0 "${labels[@]}" || return 0
  path=${paths[CHA_PICK]}; pack=${path%/roms/*}; list=${path##*/}
  if cha_core_require_wifi; then :; else
    result=$?; if ((result == 47)); then return 47; fi
    return 0
  fi
  if ! cha_download_connect; then
    cha_message "$CHA_DOWNLOAD_ERROR"
    return 0
  fi
  printf '\033[H\033[2J\n  Fetching game media for %s...\n' "$list"
  log=$(mktemp "$pack/.media-fetch.XXXXXX") || { cha_message 'Could not write to this USB stick.'; return 0; }
  if result=$(cha_list_fetch_media "$pack" "$list" 2>"$log"); then
    summary=${result%%$'\n'*}
    labels=()
    {
      printf '\n%s\n' "$summary"
      while IFS=$'\t' read -r title rom kind path; do
        [[ $path ]] || continue
        printf '%s (%s) — %s missing — %s\n' "$title" "$rom" "$kind" "$path"
        labels+=("${title:0:29} [${kind} missing]")
        details+=("$title"$'\n  '"$rom"$'\n\n  '"$kind missing"$'\n  '"$path")
      done <<< "${result#"$summary"}"
    } >> "$log"
    mv -f -- "$log" "$pack/media-fetch.log"
    sync
    if ((${#labels[@]})); then
      cha_message "${summary%% Games*}"$'\n  '"Files still missing: ${#labels[@]}."$'\n  Details follow and are saved to media-fetch.log on USB.'
      while CHA_PICK_PAGED=1 cha_pick 'MISSING GAME MEDIA' "$row" "${labels[@]}" 'Back'; do
        row=$CHA_PICK
        ((row < ${#labels[@]})) || break
        cha_message "${details[row]}"
      done
    else
      cha_message "${summary%% Games*}"$'\n  No missing files found.'
    fi
  else
    mv -f -- "$log" "$pack/media-fetch.log"
    sync
    cha_message 'Could not finish. See media-fetch.log on the USB stick.'
  fi
}

cha_core_library_menu() {
  local row=0 dir name target saved wifi_status
  local -a choices=()
  while cha_pick 'MANAGE CORES' "$row" 'Choko Core Manager' 'Edit per-game cores' 'Choose device default' \
    'Download FBNeo for CHA (2026-11-20)' 'Copy a USB core to the CHA' 'Build CPS-3 core' 'Build SNES core' 'Remove installed core' 'Back'; do
    row=$CHA_PICK
    case $row in
      0) cha_core_matrix_menu;;
      1) cha_library_manager;;
      2) cha_default_core_menu;;
      3)
        cha_pick 'WHERE TO SAVE THE CORE' 0 'Internal storage' 'USB Automatic Lists pack' || continue
        target=$(cha_core_device_dir)
        if ((CHA_PICK)); then
          cha_core_usb_directory || { cha_message 'Connect a USB stick with the Automatic Lists pack.'; continue; }
          target=$CHA_CORE_USB_DIR
        fi
        if cha_core_require_wifi; then :; else
          wifi_status=$?; if ((wifi_status == 47)); then return 47; fi
          continue
        fi
        if ! cha_download_connect; then cha_message "$CHA_DOWNLOAD_ERROR"; continue; fi
        printf '\033[H\033[2J\n  Downloading and verifying FBNeo...\n'
        if saved=$(cha_core_download "$target"); then cha_message "Installed $saved. Choose it when you are ready to test.";
        else cha_message 'Download or verification failed. Try again with Wi-Fi and enough free space.'; fi;;
      4)
        cha_core_usb_directory || { cha_message 'Connect a USB stick with the Automatic Lists pack.'; continue; }
        dir=$CHA_CORE_USB_DIR; choices=()
        while IFS= read -r name; do choices+=("$name"); done < <(cha_core_installed "$dir")
        ((${#choices[@]})) || { cha_message 'No core files found in the pack’s patches folder.'; continue; }
        cha_pick 'COPY A CORE TO INTERNAL STORAGE' 0 "${choices[@]}" || continue
        name=${choices[CHA_PICK]}
        cha_core_copy_usb_menu "$dir/$name" "$name";;
      5)
        if cha_core_require_wifi; then :; else
          wifi_status=$?; if ((wifi_status == 47)); then return 47; fi
          continue
        fi
        cha_pick 'BUILD CPS-3 CORE' 1 'Download inputs and build for personal use' 'Back' || continue
        ((CHA_PICK == 0)) || continue
        if ! cha_download_connect; then cha_message "$CHA_DOWNLOAD_ERROR"; continue; fi
        printf '\033[H\033[2J\n  Building CPS-3 locally. This downloads about 45 MiB.\n'
        if saved=$(cha_core_build_cps3 "$(cha_core_device_dir)"); then
          cha_message "Built $saved. Select it for a game in Game List Manager."
        else
          cha_message 'CPS-3 build failed. See the details above.'
        fi;;
      6)
        cha_pick 'BUILD SNES CORE' 1 'Download about 44 MiB and compile Snes9x 2005' 'Back' || continue
        ((CHA_PICK == 0)) || continue
        if cha_core_require_wifi; then :; else
          wifi_status=$?; if ((wifi_status == 47)); then return 47; fi
          continue
        fi
        if ! cha_download_connect; then cha_message "$CHA_DOWNLOAD_ERROR"; continue; fi
        printf '\033[H\033[2J\n  Building Snes9x 2005. Keep the CHA powered.\n'
        if saved=$(cha_core_build_snes "$(cha_core_device_dir)"); then
          cha_message "Built $saved."$'\n  '"Choose it for your SNES list in Game list manager."
        else
          printf '\n  SNES build failed. The core selection was kept.\n  Logs: /.choko/patches/.build-info\n'
          printf '  Press an action button to return.\n'
          cha_wait_release || :
          while :; do
            case "$("${CHA_ROOT:-}/usr/sbin/readjoysticks" j1)" in 0|1|2|3|4|5|6|7) break;; esac
          done
          cha_wait_release || :
          cha_menu_invalidate
        fi;;
      7) cha_core_remove_menu;;
      *) return 0;;
    esac
  done
  return 0
}
