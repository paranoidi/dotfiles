#!/bin/bash
# Desktop notification on segfaults in the journal, bursts collapsed:
# the first one notifies at once, then at most one "N more" summary per WINDOW seconds
# while the burst lasts. (A wmctrl crash loop once queued 30k+ popups, one per crash.)
#   segfault-watch.sh           watch the journal
#   segfault-watch.sh --stdin   read lines from stdin instead (for testing)
WINDOW=${WINDOW:-60}

collapse() {
    local line last rc count=0 quiet_until=0
    flush() {   # summary of what the window swallowed; a still-running burst gets a new window
        (( count )) || return 0
        notify-send "$count more segfaults in ${WINDOW}s" "Last: $last"
        count=0; quiet_until=$((SECONDS + WINDOW))
    }
    while :; do
        (( SECONDS >= quiet_until )) && flush
        if (( SECONDS < quiet_until )); then
            read -r -t $((quiet_until - SECONDS)) line; rc=$?
            if (( rc == 0 )); then count=$((count + 1)); last=$line; continue; fi
            (( rc > 128 )) && continue      # timeout: top of loop flushes
            flush; return 0                 # EOF
        fi
        read -r line || return 0
        notify-send "Segfault detected!" "$line"
        quiet_until=$((SECONDS + WINDOW))
    done
}

if [[ ${1:-} == --stdin ]]; then collapse; exit; fi

# One instance per user; children don't inherit the lock, so an orphaned journalctl can't hold it.
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/segfault-watch.lock"
flock -n 9 || exit 0
# -n0: skip old entries, so a login doesn't re-announce the last 10 lines.
# Kernel lines only: on Plasma our own stdout ("Executing: .../segfault-watch.sh") and dbus's
# "notify-send Segfault detected!" activation line land in the journal and matched themselves.
journalctl -k -f -n0 9>&- | grep --line-buffered 'segfault at' 9>&- | collapse
