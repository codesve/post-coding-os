#!/bin/bash
# Started by Rex in its own PTY. The shell only accepts expiring launch
# records for its own pane; leftover TUI input cannot run shell commands.
set -m
token=$1
shift
generation=idle
status=0
while true; do
    printf '\033[2J\033[3J\033[H Rex quota shell %s %s %s\n' "$token" "$generation" "$status"
    while true; do
        IFS=' ' read -r target next expires extra || exit
        if [[ $target == "$token" && $next =~ ^[[:alnum:]-]+$ && $next != "$generation" &&
            $expires =~ ^[0-9]{10}$ && -z $extra ]] && (( expires >= $(/bin/date +%s) )); then
            break
        fi
    done
    generation=$next
    printf '\033[2J\033[3J\033[H'
    "$@"
    status=$?
done
