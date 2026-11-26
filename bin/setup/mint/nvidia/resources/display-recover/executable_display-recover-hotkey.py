#!/usr/bin/env python3
# Blind hotkeys that work when X / the lock screen is dead: reads every keyboard
# directly from evdev (root, systemd unit display-recover.service).
#   Ctrl+Alt+Super+R -> display-recover.sh soft
#   Ctrl+Alt+Super+X -> display-recover.sh hard
# Installed by `display-recover.sh install`; calls the display-recover.sh next to it.
import os
import selectors
import subprocess
import evdev
from evdev import ecodes as e

SCRIPT = os.path.join(os.path.dirname(os.path.realpath(__file__)), "display-recover.sh")
MODS = {e.KEY_LEFTCTRL, e.KEY_LEFTALT, e.KEY_LEFTMETA}   # ponytail: left-hand modifiers only
ACTIONS = {e.KEY_R: "soft", e.KEY_X: "hard"}

sel = selectors.DefaultSelector()
for path in evdev.list_devices():
    dev = evdev.InputDevice(path)
    keys = dev.capabilities().get(e.EV_KEY, [])
    if MODS <= set(keys) and e.KEY_R in keys:
        sel.register(dev, selectors.EVENT_READ)
if not sel.get_map():
    raise SystemExit("no keyboard found")

# ponytail: keyboards are picked at start; an unplug raises -> Restart=always rescans.
# A keyboard plugged in later is only seen after a restart.
while True:
    for key, _ in sel.select():
        dev = key.fileobj
        for ev in dev.read():
            if ev.type == e.EV_KEY and ev.value == 1 and ev.code in ACTIONS \
                    and MODS <= set(dev.active_keys()):
                subprocess.Popen([SCRIPT, ACTIONS[ev.code]])
