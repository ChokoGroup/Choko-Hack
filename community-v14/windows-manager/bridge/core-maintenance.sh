# Shared by the Helper and the Windows recovery agent.
CORE_WORK=${CORE_WORK:-/cha-manager}
core_default_name() {
    reference=.choko/core-overrides/device-default
    if [ -e "$ROOT/$reference" ] || [ -L "$ROOT/$reference" ]; then
        regular "$reference" || return 1
        IFS= read -r selected < "$ROOT/$reference" || [ -n "${selected:-}" ] || return 1
        printf '%s\n' "${selected#device:}"
    else
        printf '%s\n' factory
    fi
}

core_cleanup_identity() (
    core=$1
    core_filename_ok "$core" || return 1
    safe_dir "$CORE" && regular "$CORE/$core" || return 1
    device=$(core_default_name) || return 1
    [ "$core" != "$device" ] || [ "${2:-}" = rename ] || return 1
    hash=$(hash_file "$CORE/$core") && size=$(file_size "$ROOT/$CORE/$core") || return 1
    # Also protect any byte-for-byte copy of the built-in CHA 1.71 FBA.
    [ "$hash" != 8c319ed07e4b0cf234ad34f63522a43312b97338c7cf307426f9c1208e4fcc31 ] || return 1
    printf 'H\t%s\t%s\n' "$hash" "$size"
    printf 'D\t%s\n' "$device"
)

core_filename_ok() {
    LC_ALL=C "$B" awk -v name="$1" 'BEGIN {
        exit !(length(name)<160 && name ~ /^[a-zA-Z0-9_. ()+-]+[.]so$/ && name!="router.so")
    }'
}

core_rename_sidecar_kind() {
    case "$1" in
        .choko/core-overrides/device-default) echo default;;
        .choko/core-overrides/*.tsv|.choko/*.cores.tsv)
            rest=${1#.choko/}; rest=${rest#core-overrides/}
            case "$rest" in */*) return 1;; esac
            echo routes;;
        .choko/*.default-core)
            case "${1#.choko/}" in */*) return 1;; esac
            echo default;;
        *) return 1;;
    esac
}

core_cleanup_plan() (
    core=$1
    mode=${2:-remove}
    identity=$(core_cleanup_identity "$core" "$mode") || return 1
    printf '%s\n' "$identity"
    device=$(core_default_name) || return 1
    if [ "$mode" = rename ] && [ "$device" = "$core" ]; then
        rel=.choko/core-overrides/device-default
        digest=$(hash_file "$rel") || return 1
        printf 'R\t%s\t%s\n' "$rel" "$digest"
    fi
    if [ -e "$ROOT/$STATE" ] || [ -L "$ROOT/$STATE" ]; then
        regular "$STATE" || return 1
        "$B" awk -F '\t' -v core="$core" -v device="$device" '
            function matches(s) {return s==core || s=="device:" core}
            function fallback(id,s) {
                s=defaults[id]
                if (s=="" || s=="-" || matches(s)) return device
                sub(/^device:/,"",s); return s
            }
            $1=="L" { titles[$2]=$3; defaults[$2]=$4 }
            { row[NR]=$0 }
            END {
                for (i=1;i<=NR;i++) {
                    $0=row[i]
                    label=($2 in titles) ? titles[$2] : $2
                    if ($1=="L" && matches($4)) printf "L\t%s\t%s\n", label, device
                    if ($1=="E" && matches($5)) printf "G\t%s\t%s\t%s\n", label, $4, fallback($2)
                }
            }' "$ROOT/$STATE" || return 1
    fi
    if [ -e "$ROOT/$ROUTES" ] || [ -L "$ROOT/$ROUTES" ]; then
        regular "$ROUTES" || return 1
        "$B" awk -F '\t' -v core="$core" -v device="$device" '
            $2==core || $2=="device:" core { printf "G\tMain carousel\t%s\t%s\n", $1, device }
        ' "$ROOT/$ROUTES" || return 1
    fi

    # Legacy launchers and manually routed lists can hold direct paths. Report
    # them without guessing how to rewrite their configuration.
    "$B" find "$ROOT/.choko" "$ROOT/opt/capcom" -maxdepth 3 \( -type f -o -type l \) \
        \( -name '*.sh' -o -name '*.nfo' -o -name '*.conf' -o -name '*.cfg' -o -name '*.core-list' \
        -o -name '*.default-core' -o -name '*.cores.tsv' -o -name '*.tsv' \) -print > "$CORE_WORK/core-files" || return 1
    LC_ALL=C "$B" sort "$CORE_WORK/core-files" > "$CORE_WORK/core-files-sorted" || return 1
    while IFS= read -r candidate; do
        rel=${candidate#"$ROOT/"}
        case "$rel" in
            "$STATE"|"$ROUTES"|.choko/core-overrides/device-default|.choko/game-library/backups/*|.choko/core-removal-backups/*|\
            .choko/game-library/saves/*|.choko/core-info/*|opt/capcom/cps3-builder/*|opt/capcom/snes-builder/*|\
            opt/capcom/choko-*.lib.sh|opt/capcom/cha-system-controls.env.sh) continue;;
        esac
        regular "$rel" || { printf 'B\t%s\n' "$rel"; continue; }
        if [ "$mode" = rename ] && kind=$(core_rename_sidecar_kind "$rel"); then
            if "$B" awk -F '\t' -v n="$core" -v k="$kind" '
                function matchref(s) {return s==n || s=="device:" n}
                k=="default" && NR==1 && matchref($0) {found=1}
                k=="routes" && NF==2 && matchref($2) {found=1}
                END {exit !found}' "$candidate"; then
                digest=$(hash_file "$rel") || return 1
                printf 'R\t%s\t%s\n' "$rel" "$digest"
                continue
            fi
        fi
        case "$rel" in "$CORE/default/$core.core.conf") printf 'B\t%s\n' "$rel"; continue;; esac
        if "$B" grep -Fq -- "$core" "$candidate"; then
            printf 'B\t%s\n' "$rel"
        else
            [ "$?" = 1 ] || return 1
        fi
    done < "$CORE_WORK/core-files-sorted"
    if [ "${CORE_SCAN_USB:-0}" = 1 ]; then
        for file in "$ROOT"/mnt/*/*.cores.tsv "$ROOT"/mnt/*/*.default-core; do
            [ -f "$file" ] || continue
            rel=${file#"$ROOT/"}
            regular "$rel" || { printf 'B\t%s\n' "$rel"; continue; }
            "$B" awk -F '\t' -v core="device:$core" -v path="$rel" '
                $1==core || $2==core {print "B\t" path; exit}' "$file" || return 1
        done
    fi
)

core_cleanup_report() {
    : > "$REPORT/COREOPS.TSV"
    : > "$REPORT/COREREN.TSV"
    while IFS= read -r name; do
        if core_cleanup_plan "$name" > "$CORE_WORK/core-plan"; then
            "$B" awk -v name="$name" '{print name "\t" $0}' "$CORE_WORK/core-plan" >> "$REPORT/COREOPS.TSV" || return 1
        fi
        if core_cleanup_plan "$name" rename > "$CORE_WORK/core-plan"; then
            "$B" awk -v name="$name" '{print name "\t" $0}' "$CORE_WORK/core-plan" >> "$REPORT/COREREN.TSV" || return 1
        fi
    done < "$REPORT/INSTALLED.TXT"
}

core_rename_save() {
    {
        IFS= read -r name && IFS= read -r replacement
    } < /cha-manager/update || fail 'Missing core rename selection'
    core_filename_ok "$replacement" && [ "$name" != "$replacement" ] || fail 'Invalid replacement filename'
    case "$replacement" in .*) fail 'Hidden core filenames are unsupported';; esac
    target="$ROOT/$CORE/$replacement"
    [ ! -e "$target" ] && [ ! -L "$target" ] || fail 'A core already has that filename'
    "$B" tail -n +3 /cha-manager/update > "$CORE_WORK/approved-rename" || fail 'Cannot read the approved core plan'
    core_rename_check
    mount_for_write
    core_rename_check
    : > "$CORE_WORK/rename-changes"
    : > "$CORE_WORK/rename-applied"
    {
        printf '%s\n' "$STATE" "$ROUTES"
        "$B" awk -F '\t' '$1=="R" {print $2}' "$CORE_WORK/approved-rename"
    } | while IFS= read -r item; do
        regular "$item" || continue
        case "$item" in
            "$STATE") kind=catalogue;;
            "$ROUTES") kind=routes;;
            *) kind=$(core_rename_sidecar_kind "$item") || exit 1;;
        esac
        if [ "$kind" = catalogue ] || [ "$kind" = routes ]; then
            "$B" awk -F '\t' -v n="$name" -v k="$kind" '
                function matchref(s) {return s==n || s=="device:" n}
                k=="catalogue" && (($1=="L" && matchref($4)) || ($1=="E" && matchref($5))) {found=1; exit}
                k=="routes" && NF==2 && matchref($2) {found=1; exit}
                END {exit !found}' "$ROOT/$item" || continue
        fi
        slot="$CORE_WORK/rename/$item"
        "$B" mkdir -p "${slot%/*}" || exit 1
        "$B" awk -F '\t' -v OFS='\t' -v n="$name" -v r="$replacement" -v k="$kind" '
            function renamed(s) {if (s==n) return r; if (s=="device:" n) return "device:" r; return s}
            k=="catalogue" && $1=="L" && $4!=renamed($4) {$4=renamed($4)}
            k=="catalogue" && $1=="E" && $5!=renamed($5) {$5=renamed($5)}
            k=="routes" && NF==2 && $2!=renamed($2) {$2=renamed($2)}
            k=="default" && NR==1 {$0=renamed($0)}
            {print}' "$ROOT/$item" > "$slot.new" || exit 1
        if "$B" cmp -s "$ROOT/$item" "$slot.new"; then continue; fi
        "$B" cp -p "$ROOT/$item" "$slot" && "$B" cmp -s "$ROOT/$item" "$slot" || exit 1
        printf '%s\n' "$item" >> "$CORE_WORK/rename-changes" || exit 1
    done || fail 'Cannot stage the new core assignments'
    # Both names refer to the same binary until all assignments have switched.
    "$B" ln -T -- "$ROOT/$CORE/$name" "$target" || fail 'Cannot publish the new core filename'
    "$B" sync
    while IFS= read -r item; do
        printf '%s\n' "$item" >> "$CORE_WORK/rename-applied" || core_rename_rollback
        core_rename_write "$CORE_WORK/rename/$item.new" "$item" || core_rename_rollback
    done < "$CORE_WORK/rename-changes"
    "$B" sync
    "$B" rm -- "$ROOT/$CORE/$name" || core_rename_rollback
    "$B" sync
    "$B" umount "$ROOT" || fail 'Core rename could not be unmounted'
    ROOT_MOUNTED=0
    "$B" mount -t ext4 -o ro,noload "$PART" "$ROOT" || fail 'Cannot verify core rename'
    ROOT_MOUNTED=1
    expected=$("$B" awk -F '\t' 'NR==1 {print $2}' "$CORE_WORK/approved-rename")
    [ "$(hash_file "$CORE/$replacement")" = "$expected" ] &&
        [ ! -e "$ROOT/$CORE/$name" ] && [ ! -L "$ROOT/$CORE/$name" ] || fail 'Core rename readback differs'
    while IFS= read -r item; do
        "$B" cmp -s "$ROOT/$item" "$CORE_WORK/rename/$item.new" || fail 'Core assignments did not match readback'
    done < "$CORE_WORK/rename-changes"
    publish OK 'Core rename verified'
}

core_rename_check() {
    [ ! -e "$target" ] && [ ! -L "$target" ] &&
        core_cleanup_plan "$name" rename > "$CORE_WORK/current-core-plan" &&
        "$B" cmp -s "$CORE_WORK/approved-rename" "$CORE_WORK/current-core-plan" ||
        fail 'Core, dependencies, default or destination changed. Open the CHA again.'
    if "$B" grep -q '^B' "$CORE_WORK/current-core-plan"; then fail 'An unmanaged dependency blocks the rename'; fi
}

core_rename_write() (
    staged=$("$B" mktemp "$ROOT/$2.rename-XXXXXX") || exit 1
    trap '"$B" rm -f "$staged"' EXIT
    "$B" cp -p "$1" "$staged" && "$B" cmp -s "$1" "$staged" && "$B" mv -fT -- "$staged" "$ROOT/$2"
)

core_rename_rollback() {
    while IFS= read -r item; do
        core_rename_write "$CORE_WORK/rename/$item" "$item" ||
            fail 'Could not restore an assignment. Both core filenames were kept.'
    done < "$CORE_WORK/rename-applied"
    "$B" sync
    "$B" rm -- "$target" || fail 'Assignments restored. Both core filenames were kept.'
    "$B" sync
    fail 'The original core and its assignments were restored'
}

core_cleanup_save() {
    IFS= read -r name < /cha-manager/update || fail 'Missing core selection'
    "$B" tail -n +2 /cha-manager/update > /cha-manager/approved-core-plan || fail 'Cannot read the approved core plan'
    core_cleanup_plan "$name" > /cha-manager/current-core-plan &&
        "$B" cmp -s /cha-manager/approved-core-plan /cha-manager/current-core-plan ||
        fail 'Core, dependencies or device default changed. Open the CHA again.'
    if "$B" grep -q '^B' /cha-manager/current-core-plan; then fail 'An unmanaged dependency blocks core removal'; fi
    mount_for_write
    core_cleanup_apply "$name" /cha-manager/approved-core-plan
    "$B" umount "$ROOT" || fail 'Core removal could not be unmounted'
    ROOT_MOUNTED=0
    "$B" mount -t ext4 -o ro,noload "$PART" "$ROOT" || fail 'Cannot verify core removal'
    ROOT_MOUNTED=1
    core_cleanup_verify "$name"
    publish OK 'Core removal verified'
}

core_cleanup_apply() {
    name=$1
    core_cleanup_plan "$name" > "$CORE_WORK/current-core-plan" &&
        "$B" cmp -s "$2" "$CORE_WORK/current-core-plan" ||
        fail 'Core, dependencies or device default changed. Reopen the core manager.'
    if "$B" grep -q '^B' "$CORE_WORK/current-core-plan"; then fail 'An unmanaged dependency blocks core removal'; fi
    safe_dir .choko || fail 'Unexpected Choko directory'
    # Keep the before/after files only in temporary working storage.
    backup=$CORE_WORK
    : > "$CORE_WORK/core-changes" || fail 'Cannot prepare the core removal'
    for item in "$STATE" "$ROUTES"; do
        regular "$item" || continue
        case "$item" in
            "$STATE")
                "$B" awk -F '\t' -v n="$name" '
                    function matches(s) {return s==n || s=="device:" n}
                    ($1=="L" && matches($4)) || ($1=="E" && matches($5)) {found=1; exit}
                    END {exit !found}' "$ROOT/$item" || continue
                "$B" awk -F '\t' -v OFS='\t' -v n="$name" '
                    function matches(s) {return s==n || s=="device:" n}
                    $1=="L" && matches($4) {$4="-"}
                    $1=="E" && matches($5) {$5="-"}
                    {print}' "$ROOT/$item" > "$backup/${item##*/}.new" || fail 'Cannot stage catalogue changes';;
            "$ROUTES")
                "$B" awk -F '\t' -v n="$name" '$2==n || $2=="device:" n {found=1; exit} END {exit !found}' "$ROOT/$item" || continue
                "$B" awk -F '\t' -v n="$name" '$2!=n && $2!="device:" n' "$ROOT/$item" > "$backup/${item##*/}.new" ||
                    fail 'Cannot stage main carousel changes';;
        esac
        if "$B" cmp -s "$ROOT/$item" "$backup/${item##*/}.new"; then
            "$B" rm -f "$backup/${item##*/}.new"
            continue
        fi
        "$B" cp -p "$ROOT/$item" "$backup/${item##*/}" &&
            "$B" cmp -s "$ROOT/$item" "$backup/${item##*/}" || fail 'Cannot verify configuration backups'
        printf '%s\n' "$item" >> "$CORE_WORK/core-changes" || fail 'Cannot record staged assignments'
    done
    "$B" sync
    while IFS= read -r item; do
        staged=$("$B" mktemp "$ROOT/${item}.windows-XXXXXX") || core_cleanup_rollback
        if ! "$B" cp "$backup/${item##*/}.new" "$staged" ||
           ! "$B" cmp -s "$backup/${item##*/}.new" "$staged" ||
           ! "$B" mv -f "$staged" "$ROOT/$item"; then
            "$B" rm -f "$staged"
            core_cleanup_rollback
        fi
    done < "$CORE_WORK/core-changes"
    "$B" sync
    "$B" rm -- "$ROOT/$CORE/$name" || core_cleanup_rollback
    "$B" sync
}

core_cleanup_verify() {
    [ ! -e "$ROOT/$CORE/$1" ] && [ ! -L "$ROOT/$CORE/$1" ] || fail 'Core is still on the CHA'
    while IFS= read -r item; do
        "$B" cmp -s "$ROOT/$item" "$backup/${item##*/}.new" || fail 'Core assignments did not match readback'
    done < "$CORE_WORK/core-changes"
}

core_cleanup_rollback() {
    while IFS= read -r item; do
        staged=$("$B" mktemp "$ROOT/${item}.rollback-XXXXXX") &&
            "$B" cp -p "$backup/${item##*/}" "$staged" &&
            "$B" cmp -s "$backup/${item##*/}" "$staged" &&
            "$B" mv -f "$staged" "$ROOT/$item" || fail 'Could not restore all assignments. Check the affected lists before retrying.'
    done < "$CORE_WORK/core-changes"
    "$B" sync
    fail 'The core was kept and the original assignments were restored'
}
