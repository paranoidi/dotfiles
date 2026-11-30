#!/usr/bin/env bash
[[ ${XDG_CURRENT_DESKTOP:-} == *Cinnamon* ]] || { echo "$0: not Cinnamon, aborting" >&2; exit 1; }
# Wayland: wmctrl/xprop/xdotool can't see windows (XWayland has no WM; wmctrl segfaults in a loop),
# so drive Cinnamon's own JS via D-Bus instead. ev() succeeds once Cinnamon is up: "(true, '<result>')"
ev() { gdbus call --session --dest org.Cinnamon --object-path /org/Cinnamon --method org.Cinnamon.Eval "$1" 2>/dev/null; }
if [[ ${XDG_SESSION_TYPE:-} == wayland ]]; then
    # Returns how many windows it moved; poll until the main window shows up
    JS='let n = 0; for (const a of global.get_window_actors()) { const w = a.meta_window;
        if (!/vesktop/i.test(w.get_wm_class()) || !/Discord/.test(w.get_title())) continue;
        w.unminimize(); w.change_workspace_by_index(1, false);
        w.maximize(imports.gi.Meta.MaximizeFlags.BOTH); n++ } n'
    until ev "$JS" | grep -q "'[1-9]"; do sleep 0.3; done
    echo "Found vesktop and moved it"
    sleep 5s
    for pid in $(pgrep -x vesktop); do renice 0 "$pid"; done
    exit 0
fi
[[ ${XDG_SESSION_TYPE:-} == x11 ]] || { echo "$0: neither X11 nor Wayland, aborting" >&2; exit 1; }

TARGET_CLASS="vesktop.vesktop"   # WM_CLASS; title changes with the open channel
TARGET_DESKTOP=1   # wmctrl uses 0-based indexing: 1 == desktop 2
SLEEP_INTERVAL=0.3

while true; do
    # Skip the splash window (same class, title "vesktop"); the main window's title starts with "Discord"
    WIN=$(wmctrl -lx | awk -v c="$TARGET_CLASS" '$3 == c && / Discord/ {print $1; exit}')
    if [[ -n "$WIN" ]]; then
        CUR=$(wmctrl -d | awk '$2 == "*" {print $1}')
        # Vesktop starts minimized; Cinnamon only un-minimizes on a real activation
        # (wmctrl -a gets blocked by focus-stealing prevention, xdotool's isn't)
        xdotool windowactivate --sync "$WIN"
        wmctrl -i -r "$WIN" -t "$TARGET_DESKTOP"
        wmctrl -i -r "$WIN" -b add,maximized_vert,maximized_horz
        wmctrl -s "$CUR"
        echo "Found vesktop and moved it"
        sleep 5s
        # Set priority to normal
        for pid in $(pgrep -x vesktop); do
          renice 0 "$pid"
        done
        exit 0
    fi
    sleep "$SLEEP_INTERVAL"
done
