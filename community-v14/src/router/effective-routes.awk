# Read the base router config first, then the user's optional ROM=core file.
# Keep alternate-core ROM paths and options only when their original route wins.
FNR == NR {
    base[++lines] = $0
    if ($0 ~ /^\[/) section = $0
    if ($0 !~ /^[[:alnum:]_.-]+=/) next
    key = substr($0, 1, index($0,"=")-1)
    value = substr($0, index($0,"=")+1)
    if (section == "[cores]") cores[key] = value
    if (section == "[routes]") defaults[key] = value
    next
}
/^[[:alnum:]_.-]+=[[:alnum:]_.-]+$/ {
    split($0, pair, "=")
    key = pair[1]; core = pair[2]
    if (key != "default" && core in cores &&
        (core == defaults["default"] || (key in defaults && core == defaults[key])))
        override[key] = core
}
END {
    if (!("default" in defaults)) exit 1
    for (i=1; i<=lines; i++) {
        line=base[i]
        if (line ~ /^\[/) section=line
        if (section == "[routes]" && line == "[routes]") {
            print line
            for (key in override)
                if (!(key in defaults)) print key "=" override[key]
            continue
        }
        if (section ~ /^\[options:/) {
            key=substr(section,10,length(section)-10)
            if (key in override && override[key] != defaults[key]) continue
        }
        if (line ~ /^[[:alnum:]_.-]+=/) {
            key=substr(line,1,index(line,"=")-1)
            if (key in override && section == "[routes]") line=key "=" override[key]
            if (key in override && section == "[roms]" && override[key] != defaults[key]) continue
        }
        print line
    }
}
