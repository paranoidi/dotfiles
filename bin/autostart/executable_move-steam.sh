#!/usr/bin/env bash
[[ ${XDG_CURRENT_DESKTOP:-} == *Cinnamon* ]] || { echo "$0: not Cinnamon, aborting" >&2; exit 1; }
# Wayland: wmctrl/xprop/xdotool can't see windows (XWayland has no WM; wmctrl segfaults in a loop),
# so drive Cinnamon's own JS via D-Bus instead. ev() succeeds once Cinnamon is up: "(true, '<result>')"
ev() { gdbus call --session --dest org.Cinnamon --object-path /org/Cinnamon --method org.Cinnamon.Eval "$1" 2>/dev/null; }
if [[ ${XDG_SESSION_TYPE:-} == wayland ]]; then
    # Returns how many windows it moved; poll until the main window shows up
    JS='let n = 0; for (const a of global.get_window_actors()) { const w = a.meta_window;
        if (!/^steam$/i.test(w.get_wm_class()) || !/^Steam$/.test(w.get_title())) continue;
        w.change_workspace_by_index(3, false);
        w.maximize(imports.gi.Meta.MaximizeFlags.BOTH); n++ } n'
    until ev "$JS" | grep -q "'[1-9]"; do sleep 0.3; done
    echo "Found steam and moved it"
    sleep 1s
    ev "$JS" >/dev/null   # Steam resizes itself after mapping: maximize again
    exit 0
fi
[[ ${XDG_SESSION_TYPE:-} == x11 ]] || { echo "$0: neither X11 nor Wayland, aborting" >&2; exit 1; }

TARGET_CLASS="steamwebhelper.steam"   # WM_CLASS; friends/chat windows share it
TARGET_DESKTOP=3   # wmctrl uses 0-based indexing: 3 == desktop 4
SLEEP_INTERVAL=0.3

while true; do
    # Main window's title is exactly "Steam"
    WIN=$(wmctrl -lx | awk -v c="$TARGET_CLASS" '$3 == c && $5 == "Steam" && NF == 5 {print $1; exit}')
    if [[ -n "$WIN" ]] && wmctrl -i -r "$WIN" -t "$TARGET_DESKTOP"; then
        echo "Found steam and moved it"
        sleep 1s
        wmctrl -i -r "$WIN" -b add,maximized_vert,maximized_horz
        exit 0
    fi
    sleep "$SLEEP_INTERVAL"
done
