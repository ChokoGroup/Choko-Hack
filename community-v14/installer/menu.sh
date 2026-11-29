# Installer menus use the Player 1 stick and any of its six action buttons.
installer_wait_for_release() {
    local held
    while :; do
        held=$("$reader" j1 j2 -b) || return 1
        [ "${#held}" -eq 16 ] || return 1
        case "$held" in
            0000000000000000) return 0;;
            *[!01]*) return 1;;
        esac
        sleep 0.1
    done
}

installer_menu() {
    local heading=$1 detail=$2 selected=$3 input index item marker deadline=
    shift 3
    local redraw=yes
    while :; do
        if [ "$redraw" = yes ]; then
            printf '\033[H\033[2J\n  %s\n\n' "$heading"
            if [ -n "$detail" ]; then printf '%s\n\n' "$detail"; fi
            index=0
            for item do
                marker='  '
                if [ "$index" = "$selected" ]; then marker='> '; fi
                printf '  %s%s\n' "$marker" "$item"
                index=$((index+1))
            done
            if [ "${installer_release_pending:-no}" = yes ]; then
                printf '\n  Release the buttons to continue.\n'
            else
                printf '\n  Player 1 joystick: Move    Action button: Confirm\n'
            fi
            redraw=no
        fi
        if [ "${installer_release_pending:-no}" = yes ]; then
            installer_wait_for_release || return 1
            installer_release_pending=no
            printf '\033[1A\r\033[2K  Player 1 joystick: Move    Action button: Confirm\n'
        fi
        if [ -z "$deadline" ] && [ "${installer_timeout:-0}" -gt 0 ]; then
            deadline=$(($(date +%s)+installer_timeout))
        fi
        input=$("$reader" j1) || return 1
        case "$input" in
            U|L) selected=$(((selected+$#-1)%$#)); redraw=yes;;
            D|R) selected=$(((selected+1)%$#)); redraw=yes;;
            0|1|2|3|4|5)
                installer_choice=$selected
                shift "$selected"
                installer_action=$1
                return 0;;
        esac
        [ -z "$deadline" ] || [ "$(date +%s)" -lt "$deadline" ] || return 1
    done
}

installer_confirm() {
    installer_menu "$1" "$2" 1 'Yes' 'No' && [ "$installer_choice" = 0 ]
}

installer_expand_choice() {
    local detail='  Recommended if you want to store extra games on the CHA
  and play them without a USB stick.
  Choose No to keep the current storage size.'
    if [ "${installer_timeout:-0}" -gt 0 ]; then
        detail="$detail
  Setup keeps the current size if you leave this unanswered."
    fi
    installer_confirm 'Maximise built-in storage?' "$detail"
}
