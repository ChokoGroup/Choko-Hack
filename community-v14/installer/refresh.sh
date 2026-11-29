# Update only the files included in this v14 maintenance release.
run_refresh() (
    root=${1%/}
    package=$2
    backup="$root/.cha-v14-backup"
    inventory="$backup/inventory"
    current_version=$(cat "$root/.choko/community-version" 2>/dev/null) || return 1
    case "$current_version" in
        14.0.0|14.1.0|14.1.1|14.1.2|"${CHA_RELEASE:-14.1.3}") ;;
        *) echo 'This CHA does not have a supported v14 installation.'; return 1;;
    esac
    [ ! -L "$backup" ] && [ -f "$inventory" ] && [ ! -L "$inventory" ] &&
        [ "$(cat "$backup/status")" = installed ] &&
        [ "$(digest "$package")" = "$PAYLOAD_SHA256" ] || {
        echo 'This CHA does not have a matching v14 installation record.'; return 1;
    }
    work=$(mktemp -d "$root/.cha-v14-refresh.XXXXXX") || return 1
    trap 'rm -rf "$work"' EXIT
    if command -v xz >/dev/null 2>&1; then
        xz -dc "$package" > "$work/payload.tar" || return 1
    else
        "$root/.choko/busybox" xz -dc "$package" > "$work/payload.tar" || return 1
    fi
    tar -xf "$work/payload.tar" -C "$work" || return 1
    rm -f "$work/payload.tar"
    cp "$inventory" "$work/prior-inventory" || return 1
    : > "$work/new-records"
    : > "$work/new-backups"

    awk -F '|' '$1=="badge" || $4==".choko/community-version" || $4=="opt/capcom/choko-ui.lib.sh" ||
        $4=="opt/capcom/reboot-fel.sh" || $4=="opt/capcom/choko-boot-media.sh" ||
        $4=="etc/init.d/S20joystick" || $4==".choko/S20joystick.choko" ||
        $4==".choko/xinput/raw_gadget.ko" || $4=="usr/sbin/cha-xinput" ||
        $4=="opt/capcom/choko-game-cores.lib.sh" || $4=="opt/capcom/choko-core-library.lib.sh" ||
        $4=="opt/capcom/choko-core-matrix.lib.sh" ||
        $4=="opt/capcom/cha-control-diagrams.txt" ||
        $4=="opt/capcom/core-router/router.so" ||
        $4=="opt/capcom/choko-game-library.lib.sh" || $4=="opt/capcom/choko-game-library-menu.lib.sh" ||
        $4=="opt/capcom/choko-library-export.lib.sh" || $4=="opt/capcom/cha-usb-export-launcher.sh" ||
        $4=="opt/capcom/choko-usb-library.lib.sh" ||
        $4=="opt/capcom/choko-list-switch.sh" || $4=="opt/capcom/cha-list-mount" ||
        $4=="opt/capcom/cha-kms-handoff.so" ||
        $4=="opt/capcom/cha-list-icon.png" || $4=="opt/capcom/cha-list-icon-over.png" || $4=="opt/capcom/cha-quick-boot.env.sh" ||
        $4=="opt/capcom/cha-list-icon-gold.png" || $4=="opt/capcom/cha-list-icon-gold-over.png" ||
        $4=="opt/capcom/cha-original-16.txt" ||
        $4=="opt/capcom/cps3-builder/build-on-cha.sh" || $4=="opt/capcom/cps3-builder/debian-armhf.tsv" ||
        $4=="opt/capcom/cps3-builder/save-nvram-on-unload.patch" ||
        $4=="opt/capcom/core-builder.lib.sh" || $4=="opt/capcom/core-maintenance.sh" ||
        $4 ~ /^opt\/capcom\/snes-builder\/(build-on-cha[.]sh|src\/cha_video[.]h|src\/cha_stat[.]c|LICENSE|LICENSING[.]md)$/ ||
        $4=="opt/capcom/cha-diagnose.sh" ||
        $4=="opt/capcom/portrait.so" || $4 ~ /^opt\/capcom\/cha-portrait\/(ribbed|classic|modern)\.png$/ ||
        $4=="opt/capcom/cha-metadata/badges.so" || $4=="etc/init.d/S11chokopoweroff" || $4=="etc/init.d/S20usbcheck"' \
        "$work/manifest" > "$work/refresh-manifest" || return 1
    while IFS='|' read -r phase mode next rel; do
        safe_path "$rel" || return 1
        record=$(awk -F '|' -v p="$rel" '$1==p {print; n++} END {exit(n>1)}' "$work/prior-inventory") || return 1
        current=-
        if [ -f "$root/$rel" ]; then
            current=$(digest "$root/$rel") || return 1
            put_file "$root/$rel" "$work/prior/$rel" || return 1
        elif [ -e "$root/$rel" ]; then
            return 1
        fi
        if [ -n "$record" ]; then
            original=${record#*|}
            previous=${original#*|}
            original=${original%%|*}
            if [ "$original" != - ]; then
                [ "$(digest "$backup/files/$rel")" = "$original" ] || return 1
            fi
        else
            case "$phase:$rel" in
                badge:*|community:opt/capcom/choko-game-cores.lib.sh|community:opt/capcom/choko-core-library.lib.sh|\
                community:opt/capcom/choko-core-matrix.lib.sh|\
                community:opt/capcom/choko-boot-media.sh|\
                community:opt/capcom/cha-control-diagrams.txt|\
                community:opt/capcom/choko-game-library.lib.sh|community:opt/capcom/choko-game-library-menu.lib.sh|\
                community:opt/capcom/choko-usb-library.lib.sh|community:opt/capcom/choko-library-export.lib.sh|\
                community:opt/capcom/cha-usb-export-launcher.sh|\
                community:opt/capcom/choko-list-switch.sh|community:opt/capcom/cha-list-mount|\
                community:opt/capcom/cha-kms-handoff.so|\
                community:opt/capcom/cha-list-icon.png|community:opt/capcom/cha-list-icon-over.png|\
                community:opt/capcom/cha-list-icon-gold.png|community:opt/capcom/cha-list-icon-gold-over.png|\
                community:opt/capcom/portrait.so|community:opt/capcom/cha-portrait/ribbed.png|\
                community:opt/capcom/cha-portrait/classic.png|community:opt/capcom/cha-portrait/modern.png|\
                community:opt/capcom/cha-original-16.txt|\
                community:opt/capcom/cps3-builder/build-on-cha.sh|community:opt/capcom/cps3-builder/debian-armhf.tsv|\
                community:opt/capcom/cps3-builder/save-nvram-on-unload.patch|community:opt/capcom/core-builder.lib.sh|\
                community:opt/capcom/core-maintenance.sh|\
                community:opt/capcom/snes-builder/build-on-cha.sh|community:opt/capcom/snes-builder/src/cha_video.h|\
                community:opt/capcom/snes-builder/src/cha_stat.c|community:opt/capcom/snes-builder/LICENSE|\
                community:opt/capcom/snes-builder/LICENSING.md) ;;
                *) return 1;;
            esac
            original=$current
            previous=$current
            printf '%s|%s|%s\n' "$rel" "$original" "$previous" >> "$work/new-backups" || return 1
        fi
        if [ "$current" != "$previous" ] && [ "$current" != "$next" ]; then
            echo "This file has changed since installation: $rel"; return 1
        fi
        [ "$(digest "$work/payload/$rel")" = "$next" ] &&
            chmod "$mode" "$work/payload/$rel" &&
            printf '%s|%s|%s\n' "$rel" "$original" "$next" >> "$work/new-records" || return 1
    done < "$work/refresh-manifest"

    # Record previously unmanaged badges before writing them so the original
    # files and Undo information survive an interrupted refresh.
    while IFS='|' read -r rel original previous; do
        if [ "$original" != - ]; then
            safe_path ".cha-v14-backup/files/$rel" &&
                put_file "$work/prior/$rel" "$backup/files/$rel" &&
                [ "$(digest "$backup/files/$rel")" = "$original" ] || return 1
        fi
    done < "$work/new-backups"
    cat "$work/prior-inventory" "$work/new-backups" > "$work/baseline-inventory" || return 1
    if [ -s "$work/new-backups" ]; then
        cmp -s "$inventory" "$work/prior-inventory" &&
            put_file "$work/baseline-inventory" "$inventory" || return 1
        sync
    fi

    awk -F '|' 'NR==FNR {row[$1]=$0; next} {print ($1 in row) ? row[$1] : $0}' \
        "$work/new-records" "$work/baseline-inventory" > "$work/new-inventory" || return 1
    applied=
    while IFS='|' read -r rel original next; do
        if [ ! -f "$root/$rel" ] || [ "$(digest "$root/$rel")" != "$next" ]; then
            if ! put_file "$work/payload/$rel" "$root/$rel" ||
               [ "$(digest "$root/$rel")" != "$next" ]; then
                break
            fi
        fi
        applied=$rel
    done < "$work/new-records"
    sync
    # The startup is last. Its verified write means every earlier file finished.
    if [ "$applied" = etc/init.d/S20usbcheck ] &&
        cmp -s "$inventory" "$work/baseline-inventory" &&
        put_file "$work/new-inventory" "$inventory"; then
        sync
        printf 'Choko v%s updated successfully.\n' "${CHA_RELEASE:-14.1.3}"
        return 0
    fi
    restored=yes
    while IFS='|' read -r rel original next; do
        if [ -f "$work/prior/$rel" ]; then
            put_file "$work/prior/$rel" "$root/$rel" &&
                cmp -s "$work/prior/$rel" "$root/$rel" || restored=no
        else
            rm -f "$root/$rel" || restored=no
        fi
    done < "$work/new-records"
    sync
    if [ "$restored" = no ]; then
        echo 'The update could not restore every file. Retry with the same USB package.'
    else
        echo 'The update did not complete. The previous v14 files were restored.'
    fi
    return 1
)
