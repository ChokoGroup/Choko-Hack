#!/usr/bin/bash
# Run one Capcom instance at a time, each with its own list mounts.
handoff_trace() {
  local seconds
  [[ ${CHA_HANDOFF_TRACE:-} && ! -L $CHA_HANDOFF_TRACE ]] || return 0
  IFS=' ' read -r seconds _ </proc/uptime || return 0
  printf '%s switch=%s %s\n' "$seconds" "$CHA_HANDOFF_CASE" "$1" 2>/dev/null >>"$CHA_HANDOFF_TRACE" || :
}

load_launcher() {
  for library in preferences ui game-cores core-library game-library usb-library; do
    . "/opt/capcom/choko-$library.lib.sh"
  done
  cha_message() { printf '%s\n' "$1" >&2; }
  cha_library_init
}

if [[ $1 == worker ]]; then
  session=$2
  load_launcher
  . "$session/catalogue.sh" || exit 125
  # Automatic Lists treats a missing version as old firmware and may reboot.
  [[ $CHOKOVERSION == 14.* ]] || exit 125
  export CHOKOVERSION LUCKY
  if [[ ${CHA_LIST_RELOAD:-0} == 1 ]]; then
    runMenuOption "$3" >/dev/null 2>&1 || exit 125
    handoff_trace "next list prepared"
    if /opt/capcom/cha-list-mount --show-frame "$session/loading-frame"; then
      handoff_trace "late framebuffer repaint completed"
    else
      handoff_trace "late framebuffer repaint unavailable"
    fi
  else
    runMenuOption "$3" || exit 125
  fi
  cd /opt/capcom || exit 125
  exec /opt/capcom/cha-diagnose.sh
fi

session=/run/cha-carousel
[[ -d $session && ! -L $session && -s $session/catalogue.sh ]] || exit 125
. "$session/catalogue.sh" || exit 125
current=$initial
previous=
export CHA_LIST_SESSION=$session
if [[ -f /mnt/CHA-HANDOFF-TRACE.flag && ! -L /mnt/CHA-HANDOFF-TRACE.flag &&
      ! -L /mnt/CHA-HANDOFF-TRACE.txt ]]; then
  export CHA_HANDOFF_TRACE=/mnt/CHA-HANDOFF-TRACE.txt CHA_HANDOFF_CASE=0
  handoff_trace "test session started"
fi
child=
stop_carousel() {
  if [[ $child ]]; then kill "$child" 2>/dev/null; wait "$child"; fi
  if [[ ${CHA_LIST_RUN:-} ]]; then rm -rf -- "$CHA_LIST_RUN"; fi
  rm -f -- "$session/loading-frame"
  exit 0
}
trap stop_carousel TERM INT
while :; do
  export CHA_LIST_RUN
  CHA_LIST_RUN=$(mktemp -d "$session/list.XXXXXX") || exit 125
  rm -f -- "$session/request"
  export CHA_LIST_CURRENT=$current
  if [[ ${CHA_LIST_RELOAD:-0} == 1 ]]; then
    if /opt/capcom/cha-list-mount --show-frame "$session/loading-frame"; then
      handoff_trace "early framebuffer repaint completed"
    else
      handoff_trace "early framebuffer repaint unavailable"
    fi
  fi
  /opt/capcom/cha-list-mount /opt/capcom/choko-list-switch.sh worker "$session" "$current" &
  child=$!
  wait "$child"
  result=$?; child=
  if [[ $result == 0 && ! -f $CHA_LIST_RUN/ready ]]; then result=125; fi
  rm -rf -- "$CHA_LIST_RUN"
  if [[ $result == 73 && -f $session/request ]] &&
     IFS= read -r choice < "$session/request" &&
     [[ $choice =~ ^[0-9]{1,3}$ && $choice != "$current" && ${switchable[$choice]:-} ]]; then
    previous=$current
    current=$choice
    export CHA_LIST_RELOAD=1
    if [[ ${CHA_HANDOFF_TRACE:-} ]]; then
      CHA_HANDOFF_CASE=$((CHA_HANDOFF_CASE+1))
      handoff_trace "old carousel exited, starting next list"
    fi
    continue
  fi
  if [[ $result -ne 0 ]]; then
    if [[ $previous ]]; then
      current=$previous
      previous=
      continue
    elif [[ $current != "$fallback" ]]; then
      current=$fallback
      continue
    fi
    # The test may fail before SDL starts. Restore the normal launcher without
    # relying on any mounts from the failed child.
    rm -f -- "$session/loading-frame"
    unset CHA_LIST_SESSION CHA_LIST_RUN CHA_LIST_CURRENT CHA_LIST_RELOAD
    export CHA_LIST_RECOVERY=1
    load_launcher
    runMenuOption "$fallback" || exit "$result"
    exec /opt/capcom/cha-diagnose.sh
  fi
  rm -f -- "$session/loading-frame"
  exit "$result"
done
