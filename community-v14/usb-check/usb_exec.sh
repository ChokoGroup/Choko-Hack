#!/bin/sh

folder=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || exit 202
printf '\033[H\033[2J'
if sh "$folder/check.sh"; then
    sh "$folder/fel-status.sh" || :
fi
printf '\n  This check made no changes.\n  Press an action button or Coin to return.\n'
if [ -x /usr/sbin/readjoysticks ]; then
    attempts=0
    while [ "$attempts" -lt 30 ]; do
        case "$(/usr/sbin/readjoysticks j1)" in
            0|1|2|3|4|5|6|7) break;;
        esac
        attempts=$((attempts+1))
    done
else
    sleep 5
fi
exit 202
