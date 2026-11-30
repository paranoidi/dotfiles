#!/usr/bin/env bash
[[ ${XDG_CURRENT_DESKTOP:-} == *Cinnamon* ]] || { echo "$0: not Cinnamon, aborting" >&2; exit 1; }
# Wayland: wmctrl/xprop/xdotool can't see windows (XWayland has no WM; wmctrl segfaults in a loop),
# so drive Cinnamon's own JS via D-Bus instead. ev() succeeds once Cinnamon is up: "(true, '<result>')"
ev() { gdbus call --session --dest org.Cinnamon --object-path /org/Cinnamon --method org.Cinnamon.Eval "$1" 2>/dev/null; }
if [[ ${XDG_SESSION_TYPE:-} == wayland ]]; then
    # Signal handler inside Cinnamon (lives as long as the session); re-running replaces it
    JS='const wm = global.workspace_manager;
        if (global.__wezFollowWs1) wm.disconnect(global.__wezFollowWs1);
        global.__wezFollowWs1 = wm.connect("active-workspace-changed", () => {
            if (wm.get_active_workspace_index() !== 0) return;
            for (const a of global.get_window_actors()) { const w = a.meta_window;
                if (/wezterm/i.test(w.get_wm_class()) && !w.is_on_all_workspaces()) w.change_workspace_by_index(0, false); }
        }); true'
    until ev "$JS" | grep -q '^(true'; do sleep 1; done
    exit 0
fi
[[ ${XDG_SESSION_TYPE:-} == x11 ]] || { echo "$0: neither X11 nor Wayland, aborting" >&2; exit 1; }
# Move all WezTerm windows to workspace 1 whenever workspace 1 is entered.
CLASS="org.wezfurlong.wezterm.org.wezfurlong.wezterm"
xprop -root -spy _NET_CURRENT_DESKTOP | while read -r line; do
    [[ ${line##* } == 0 ]] || continue
    wmctrl -lx | awk -v c="$CLASS" '$3 == c && $2 != 0 && $2 != -1 {print $1}' |
        xargs -r -I{} wmctrl -i -r {} -t 0
done
