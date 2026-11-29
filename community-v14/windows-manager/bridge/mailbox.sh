# The host owns this temporary FAT filesystem. Read just the preallocated
# command sector while USB storage is running. Never mount it on the CHA.
mailbox_create() {
    "$B" cp /cha-manager/inbox.seed /cha-manager/inbox.img &&
        "$B" dd if=/dev/zero of=/cha-manager/inbox.img bs=512 seek=147455 count=1 conv=notrunc 2>/dev/null &&
        "$B" printf '%s' "$TOKEN" |
            "$B" dd of=/cha-manager/inbox.img bs=512 seek=141859 conv=notrunc 2>/dev/null
}

mailbox_restart_requested() {
    "$B" dd if=/cha-manager/inbox.img bs=512 skip=2596 count=1 2>/dev/null |
        "$B" tr '\000' '\n' > /cha-manager/header
    {
        IFS= read -r magic && IFS= read -r session &&
        IFS= read -r request && IFS= read -r action
    } < /cha-manager/header || return 1
    [ "$magic" = CHA-INBOX-1 ] && [ "$session" = "$TOKEN" ] &&
        [ "${#request}" = 32 ] && [ "$action" = fel ] || return 1
    case "$request" in *[!a-f0-9]*) return 1 ;; esac
}
