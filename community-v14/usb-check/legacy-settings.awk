# Read the eight persisted assignments from upstream Choko 13.3.0 as data.
BEGIN {
    remember("wait_for_USB_countdown", "7", "    ")
    remember("wait_in_menu_countdown", "5", "    ")
    remember("stop_countdown_default", "\"N\"", "    ")
    remember("menu_default_option", "\"none\"", "    ")
    remember("persistent_Joystick_Mode", "\"No\"", "    ")
    remember("Golden_UI_easter_egg", "\"random\"", "    ")
    remember("menu_font_name", "\"default\"", "    ")
    remember("wanted_screen_resolution", "\"auto\"", "")
}

function remember(name, value, indent) {
    default_value[name] = value
    prefix[name] = indent "_var_" name "="
}

function valid(name, value) {
    if (name ~ /^wait_/) return value ~ /^(0|[1-9][0-9]?)$/
    if (name == "stop_countdown_default") return value ~ /^(Y|N)$/
    if (name == "persistent_Joystick_Mode") return value ~ /^(Yes|No)$/
    if (name == "Golden_UI_easter_egg") return value ~ /^(random|always|never)$/
    if (name == "menu_font_name") return value ~ /^[A-Za-z0-9_-]+$/
    if (name == "wanted_screen_resolution") return value ~ /^(auto|720p)$/
    if (name == "menu_default_option")
        return length(value) > 0 && value !~ /[[:cntrl:]"\`$\\]/
    return 0
}

{
    for (name in prefix) {
        if (!seen[name] && index($0, prefix[name]) == 1) {
            token = substr($0, length(prefix[name]) + 1)
            if (default_value[name] ~ /^"/) {
                if (token !~ /^".*"$/) failed = 1
                token = substr(token, 2, length(token) - 2)
            }
            if (!valid(name, token)) failed = 1
            settings[name] = token
            seen[name] = 1
            if (mode == "normalize") $0 = prefix[name] default_value[name]
            break
        }
    }
    if (mode == "normalize") print
}

END {
    for (name in prefix)
        if (!seen[name]) failed = 1
    if (failed) exit 2
    if (mode == "config") {
        print "skip_games_list Off"
        print "input_delay " settings["wait_for_USB_countdown"]
        print "helper_timeout " (settings["stop_countdown_default"] == "Y" ? 0 : settings["wait_in_menu_countdown"])
        print "gold " settings["Golden_UI_easter_egg"]
        print "font " settings["menu_font_name"]
        print "resolution " settings["wanted_screen_resolution"]
        print "persistent_joystick " settings["persistent_Joystick_Mode"]
        print "default_list " settings["menu_default_option"]
        print "pause_delay 300"
    }
}
