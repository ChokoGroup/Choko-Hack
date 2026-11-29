# Shared first-install and USB transaction. The release builder inserts
# PAYLOAD_SHA256 and the launcher below this file.

frontend_sha=6c949a00d328c0fdd509b50aaa59d7845e8f2772e6060bfff9a1bf150f8f5a75
upstream_sha=83c6db05c5b9f11c976bc34fe1d203d7063c00f5cadd3d9b1e62f4d48610fd6f
kernel_sha=d1d35fde176e2c6f3462936742f3fb4550a07a746c6a2238da319f12a47e67e2
factory_kernel_sha=de3c3a02a6a5e07075968ea3810a1df8e922810849486d67d1a414599d46b016

digest() {
    result=$(sha256sum < "$1") || return 1
    printf '%s\n' "${result%% *}"
}

safe_path() {
    remaining=$1
    parent=$root
    while [ -n "$remaining" ]; do
        part=${remaining%%/*}
        case "$part" in ''|.|..) return 1;; esac
        parent="$parent/$part"
        [ ! -L "$parent" ] || return 1
        [ "$remaining" != "$part" ] || break
        remaining=${remaining#*/}
    done
}

put_file() {
    source_file=$1
    destination=$2
    parent_dir=${destination%/*}
    mkdir -p "$parent_dir" || return 1
    pending=$(mktemp "$parent_dir/.cha-v14.XXXXXX") || return 1
    if cp -p "$source_file" "$pending" && mv -f "$pending" "$destination"; then
        return 0
    fi
    rm -f "$pending"
    return 1
}

record_original() {
    rel=$1
    original=-
    if [ -f "$root/$rel" ]; then
        original=$(digest "$root/$rel") || return 1
        put_file "$root/$rel" "$backup/files/$rel" || return 1
        [ "$(digest "$backup/files/$rel")" = "$original" ] || return 1
    fi
    printf '%s|%s|%s\n' "$rel" "$original" "$2" >> "$backup/inventory"
}

restore_files() {
    policy=$1
    while IFS='|' read -r rel original installed; do
        safe_path "$rel" || return 1
        current=-
        if [ -f "$root/$rel" ]; then
            current=$(digest "$root/$rel") || return 1
        elif [ -e "$root/$rel" ]; then
            return 1
        fi
        if [ "$current" = "$original" ]; then
            continue
        fi
        if [ "$current" != "$installed" ]; then
            printf 'Keeping changed file %s. Undo needs review.\n' "$rel" >&2
            return 1
        fi
        if [ "$original" = - ]; then
            [ "$policy" = verify ] || rm -f "$root/$rel" || return 1
        else
            [ "$(digest "$backup/files/$rel")" = "$original" ] || return 1
            [ "$policy" = verify ] || put_file "$backup/files/$rel" "$root/$rel" || return 1
        fi
    done < "$backup/inventory"
}

install_files() {
    while IFS='|' read -r phase mode hash rel; do
        if [ "$phase" = base ] && [ "$route" = upgrade ]; then
            continue
        fi
        safe_path "$rel" || return 1
        [ ! -e "$root/$rel" ] || [ -f "$root/$rel" ] || return 1
        [ "$(digest "$work/payload/$rel")" = "$hash" ] || return 1
        chmod "$mode" "$work/payload/$rel" || return 1
        record_original "$rel" "$hash" || return 1
    done < "$work/manifest"
    sync
    while IFS='|' read -r rel original installed; do
        if [ "$patch_fel" = yes ] && [ "$rel" = "$startup" ]; then
            fel_enable "$backup" || return "$?"
        fi
        put_file "$work/payload/$rel" "$root/$rel" || return 1
        [ "$(digest "$root/$rel")" = "$installed" ] || return 1
    done < "$backup/inventory"
    sync
}

run_install() (
    route=$1
    root=${2%/}
    boot=${3%/}
    package=$4
    startup=etc/init.d/S20usbcheck
    settings=.choko/boot-settings.conf
    backup="$root/.cha-v14-backup"
    patch_fel=no

    if [ "$route" = undo ] || [ "$route" = verify-undo ]; then
        [ ! -L "$backup" ] && [ -f "$backup/inventory" ] &&
            [ "$(cat "$backup/route")" = upgrade ] || return 1
        restore_files verify || return 1
        [ "$route" = undo ] || return 0
        restore_files apply || return 1
        printf '%s\n' undone > "$backup/status"
        history=$(mktemp -d "$root/.cha-v14-undone.XXXXXX") || return 1
        rmdir "$history" && mv "$backup" "$history" || return 1
        sync
        return 0
    fi
    [ "$(digest "$root/opt/capcom/capcom")" = "$frontend_sha" ] || {
        echo 'The Capcom program does not match CHA 1.71.'; return 1;
    }
    case "$(digest "$boot/zImage")" in
        "$kernel_sha"|"$factory_kernel_sha") ;;
        *) echo 'The CHA boot kernel differs from the supported versions.'; return 1;;
    esac
    printf '%s\n' "$PAYLOAD_SHA256" | grep -Eq '^[a-f0-9]{64}$' || return 1
    [ "$(digest "$package")" = "$PAYLOAD_SHA256" ] || {
        echo 'Installer payload checksum failed.'; return 1;
    }
    [ ! -e "$backup" ] && [ ! -L "$backup" ] || {
        echo 'An earlier installation record exists. Review or undo it first.'; return 1;
    }
    [ "$(df -Pk "${root:-/}" | awk 'END { print $4 }')" -ge 24576 ] || {
        echo 'At least 24 MiB of free Linux storage is required for staging.'; return 1;
    }
    work=$(mktemp -d "$root/.cha-v14-stage.XXXXXX") || return 1
    trap 'rm -rf "$work"' EXIT
    if command -v xz >/dev/null 2>&1; then
        xz -dc "$package" > "$work/payload.tar" || return 1
    else
        "$root/.choko/busybox" xz -dc "$package" > "$work/payload.tar" || return 1
    fi
    tar -xf "$work/payload.tar" -C "$work" || return 1
    rm -f "$work/payload.tar"

    case "$route" in
        first)
            [ ! -e "$root/$startup" ] && [ ! -L "$root/$startup" ] &&
                [ ! -e "$root/.choko" ] && [ ! -L "$root/.choko" ] || {
                echo 'First install requires a factory layout.'; return 1;
            }
            # The factory 1.71 image has an fstab entry but no mount point.
            [ ! -L "$root/boot" ] && mkdir -p "$root/boot" || {
                echo 'Could not create the boot partition mount point.'; return 1;
            };;
        upgrade)
            [ ! -e "$root/.choko/runafterupdate" ] && [ -r "$root/$startup" ] || {
                echo 'Finish the upstream Choko setup first.'; return 1;
            }
            awk -v mode=normalize -f "$work/legacy-settings.awk" "$root/$startup" > "$work/normalized" || return 1
            [ "$(digest "$work/normalized")" = "$upstream_sha" ] || {
                echo 'The existing startup is outside the v13.3.0 upgrade path.'; return 1;
            }
            if [ "${5:-MMC}" = SD ]; then
                cha_boot_matches_root && [ "$cha_media" = SD ] || return 1
            else
                fel_preflight || return 1
                patch_fel=yes
            fi
            if [ ! -e "$root/$settings" ]; then
                mkdir -p "$work/payload/.choko" || return 1
                awk -v mode=config -f "$work/legacy-settings.awk" "$root/$startup" > "$work/payload/$settings" || return 1
                # Keep the activation entry last.
                {
                    printf 'community|644|%s|%s\n' "$(digest "$work/payload/$settings")" "$settings"
                    cat "$work/manifest"
                } > "$work/with-settings" && mv "$work/with-settings" "$work/manifest" || return 1
            fi;;
        *) return 1;;
    esac

    mkdir "$backup" || return 1
    printf '%s\n' "$route" > "$backup/route" || return 1
    : > "$backup/inventory" || return 1
    printf '%s\n' preparing > "$backup/status" || return 1
    install_result=0
    install_files || install_result=$?
    if [ "$install_result" -eq 0 ]; then
        printf '%s\n' installed > "$backup/status" || install_result=1
    fi
    if [ "$install_result" -ne 0 ]; then
        if [ "$patch_fel" = yes ] && [ "$install_result" -ne 2 ]; then
            fel_undo "$backup" || install_result=2
        fi
        if restore_files verify && restore_files apply; then
            printf '%s\n' undone > "$backup/status"
        fi
        sync
        echo 'Installation did not complete. The backup inventory is retained.'
        return "$install_result"
    fi
    sync
    printf 'CHA Community Update v%s installed.\n' "${CHA_RELEASE:-14.1.3}"
)
