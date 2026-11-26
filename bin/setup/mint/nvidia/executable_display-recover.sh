#!/bin/bash
# Blind display recovery for the NVIDIA + Samsung G80SD hangs.
# Background: ~/projects/homelab/mint-desktop.md
#
#   display-recover.sh [soft]   # dpms cycle, reprobe, restore a NULL metamode (Ctrl+Alt+Super+R)
#   display-recover.sh hard     # reload nvidia stack, kills session          (Ctrl+Alt+Super+X)
#   display-recover.sh install  # copy to /usr/local/lib/display-recover, enable the hotkey unit
#   display-recover.sh uninstall
#
# soft/hard run as root (from the hotkey unit, or `sudo` over ssh). The X user is
# whoever owns the :0 session; override with DISPLAY_RECOVER_USER=name.
#
# WHY soft is dpms-only: an earlier version did `xrandr DP-0 --off; --auto`. On
# 2026-09-10 17:13 that tore down the (healthy) display and --auto could not rebuild
# the fractional-scaling metamode (3840x2160_240 @5120x2880 + Transform), triggering
# Xid 31 MMU fault -> 117x Xid 13 -> wedged GPU. Never take the only output offline
# as a "recovery": if soft does not bring it back, escalate to hard.
#
# WHY soft cycles DPMS and reprobes: on 2026-09-19 02:18 the G80SD did not come back
# from DPMS-off (no HPD pulse, nothing logged, X thinks DP-0 is on) and a plain
# `dpms force on` was a no-op. Unplugging the cable fixed it: the HPD pulse forces
# disconnected -> mode NULL -> connected -> modeset, which Cinnamon handles fine.
# `ProbeDisplays` makes the driver re-detect over AUX (software hotplug); the DPMS
# off->on first re-sends the D3->D0 wake the monitor missed.
#
# WHY soft restores a NULL metamode: on 2026-10-15 the monitor woke (HPD -> mode
# NULL -> connected) but Cinnamon never re-applied its mode; X sat at metamode NULL
# with a dark screen. Re-applying the last real mode X logged — the exact string,
# not xrandr --auto (see 09-10) — brought it back on the first press.
#
# WHY hard reloads the modules: on 2026-09-17 20:38 the hang was
# "nvidia-modeset: Idling display engine timed out" — the display engine itself is
# wedged, so `systemctl restart lightdm` just made the new X hang in the same
# modeset (black screen, ended in a power-button reset). Only a driver reload or a
# reboot clears it; a clean reboot at least keeps the journal.
set -u

LIBDIR=/usr/local/lib/display-recover
UNIT=display-recover.service
SRC=$(dirname "$(realpath "$0")")

log() { logger -t display-recover "$*"; }

need_root() {
    [[ $EUID -eq 0 ]] || exec sudo -- "$0" "$@"
}

# Owner of the active X session on :0, via logind.
x_user() {
    [[ -n ${DISPLAY_RECOVER_USER:-} ]] && { echo "$DISPLAY_RECOVER_USER"; return; }
    local s
    for s in $(loginctl list-sessions --no-legend | awk '{print $1}'); do
        if [[ $(loginctl show-session "$s" -p Display --value) == ":0" ]]; then
            loginctl show-session "$s" -p Name --value; return
        fi
    done
}

x() {
    local u home
    u=$(x_user); [[ -n $u ]] || { log "no X session on :0"; return 1; }
    home=$(getent passwd "$u" | cut -d: -f6)
    timeout 10 runuser -u "$u" -- env DISPLAY=:0 XAUTHORITY="$home/.Xauthority" "$@"
}

# The evidence we never had: kernel log at the moment the screen was dead.
# dmesg, not journalctl: on 09-17 journalctl wrote a 0-byte file here.
dump_dmesg() { dmesg | tail -n 150 > "/var/tmp/display-recover-$(date +%F_%H%M%S).log" 2>&1; }

soft() {
    dump_dmesg
    log "soft recovery: dpms off/on, then ProbeDisplays"
    x xset dpms force off; sleep 8
    x xset dpms force on;  sleep 8
    x nvidia-settings -q ProbeDisplays >/dev/null
    log "probe rc=$?"
    if x nvidia-settings -q CurrentMetaMode -t | grep -q ':: NULL'; then
        local mode
        mode=$(grep -o 'Setting mode "DP-0:[^"]*' /var/log/Xorg.0.log | tail -n 1 | cut -d'"' -f2)
        if [[ -n $mode ]]; then
            x nvidia-settings --assign CurrentMetaMode="$mode" >/dev/null
            log "metamode was NULL, re-applied '$mode' (rc=$?)"
        else
            log "metamode is NULL and no previous mode in Xorg.0.log"
        fi
    fi
    log "soft recovery done"
}

hard() {
    dump_dmesg
    log "hard recovery: stop lightdm, reload nvidia modules"
    systemctl stop lightdm; sleep 2
    fuser -k /dev/nvidia* 2>/dev/null; sleep 1
    # ponytail: a modprobe stuck in D state ignores timeout; reboot may then hang too -> Alt+SysRq+B
    if timeout 60 modprobe -r nvidia_drm nvidia_modeset nvidia_uvm nvidia; then
        log "modules unloaded, starting lightdm"; systemctl start lightdm
    else
        log "module unload failed -> clean reboot"; systemctl reboot
    fi
}

install_() {
    python3 -c 'import evdev' 2>/dev/null || apt-get install -y python3-evdev
    # Root-owned copy: the unit runs as root, so it must not exec a user-writable file.
    install -d -m 755 "$LIBDIR"
    install -m 755 "$SRC/display-recover.sh" "$LIBDIR/"
    install -m 755 "$SRC/resources/display-recover/display-recover-hotkey.py" "$LIBDIR/"
    install -m 644 "$SRC/resources/display-recover/$UNIT" "/etc/systemd/system/$UNIT"
    systemctl daemon-reload
    systemctl enable "$UNIT"
    systemctl restart "$UNIT"
    sleep 1
    systemctl --no-pager status "$UNIT" | head -n 5
    echo "Test on a live desktop: Ctrl+Alt+Super+R, screen flickers, then: journalctl -t display-recover"
}

uninstall_() {
    systemctl disable --now "$UNIT" 2>/dev/null
    rm -f "/etc/systemd/system/$UNIT"
    rm -rf "$LIBDIR"
    systemctl daemon-reload
    echo "removed $UNIT and $LIBDIR"
}

case "${1:-soft}" in
    soft)      need_root "$@"; soft ;;
    hard)      need_root "$@"; hard ;;
    install)   need_root "$@"; install_ ;;
    uninstall) need_root "$@"; uninstall_ ;;
    -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//' ;;
    *)         echo "usage: $0 [soft|hard|install|uninstall|-h]" >&2; exit 2 ;;
esac
