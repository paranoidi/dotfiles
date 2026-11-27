local wezterm = require 'wezterm'
local config = wezterm.config_builder()
config.initial_cols = 120
config.initial_rows = 40
local act = wezterm.action

config.colors = {
  foreground = "#d3d7cf",
  background = "#232528",
  ansi = {
    "#2e3436", "#e66666", "#a2bd68", "#f0c674",
    "#6485ab", "#b294bb", "#8abeb7", "#d3d7cf",
  },
  brights = {
    "#555753", "#f75252", "#9ad949", "#ffdd55",
    "#7baae0", "#c397d8", "#70c0b1", "#eeeeec",
  },
}

config.enable_tab_bar = false
-- Run via XWayland: Muffin (Cinnamon Wayland) has no xdg-decoration protocol, and with the
-- tab bar off WezTerm draws no title bar of its own. No-op on X11 sessions.
config.enable_wayland = false
config.use_resize_increments = true
-- Explicit CJK fallback: without it, listings with CJK filenames lagged badly when
-- paging in TUIs (up to ~1s per page), most likely from WezTerm searching system
-- fonts for each new glyph. Mono variant keeps CJK glyphs exactly two cells wide.
config.font = wezterm.font_with_fallback({
  "FiraCode Nerd Font",
  "Noto Sans Mono CJK JP",
})
config.harfbuzz_features = {'calt=0', 'clig=0', 'liga=0'}
-- config.custom_block_glyphs = false
config.window_padding = { left = 0, right = 0, top = 0, bottom = 0 }
config.font_size = 13.5
config.max_fps = 120
config.warn_about_missing_glyphs = false

config.keys = {
  -- suppress fullscreen toggle so tmux gets M-Enter
  { key = 'Return', mods = 'ALT', action = act.DisableDefaultAssignment },
  -- Ctrl+Backspace deletes previous word: send Ctrl-W so legacy apps (fish, vim) get it too
  { key = 'Backspace', mods = 'CTRL', action = act.SendKey { key = 'w', mods = 'CTRL' } },
}

config.mouse_bindings = {
  -- Ctrl+click drag = block selection
  { event = { Down = { streak = 1, button = 'Left' } },   mods = 'CTRL',     action = act.SelectTextAtMouseCursor 'Block' },
  { event = { Drag = { streak = 1, button = 'Left' } },   mods = 'CTRL',     action = act.ExtendSelectionToMouseCursor 'Block' },
  { event = { Up   = { streak = 1, button = 'Left' } },   mods = 'CTRL',     action = act.CompleteSelection 'ClipboardAndPrimarySelection' },

  -- defaults
  { event = { Down = { streak = 1, button = 'Left' } },   mods = 'NONE',     action = act.SelectTextAtMouseCursor 'Cell' },
  { event = { Down = { streak = 2, button = 'Left' } },   mods = 'NONE',     action = act.SelectTextAtMouseCursor 'Word' },
  { event = { Down = { streak = 3, button = 'Left' } },   mods = 'NONE',     action = act.SelectTextAtMouseCursor 'Line' },
  { event = { Drag = { streak = 1, button = 'Left' } },   mods = 'NONE',     action = act.ExtendSelectionToMouseCursor 'Cell' },
  { event = { Drag = { streak = 2, button = 'Left' } },   mods = 'NONE',     action = act.ExtendSelectionToMouseCursor 'Word' },
  { event = { Drag = { streak = 3, button = 'Left' } },   mods = 'NONE',     action = act.ExtendSelectionToMouseCursor 'Line' },
  { event = { Up   = { streak = 1, button = 'Left' } },   mods = 'NONE',     action = act.CompleteSelectionOrOpenLinkAtMouseCursor 'ClipboardAndPrimarySelection' },
  { event = { Up   = { streak = 2, button = 'Left' } },   mods = 'NONE',     action = act.CompleteSelection 'ClipboardAndPrimarySelection' },
  { event = { Up   = { streak = 3, button = 'Left' } },   mods = 'NONE',     action = act.CompleteSelection 'ClipboardAndPrimarySelection' },
  { event = { Down = { streak = 1, button = 'Middle' } }, mods = 'NONE',     action = act.PasteFrom 'PrimarySelection' },
  { event = { Down = { streak = 1, button = 'Left' } },   mods = 'CTRL|SHIFT', action = act.OpenLinkAtMouseCursor },
  { event = { Drag = { streak = 1, button = 'Left' } },   mods = 'CTRL|SHIFT', action = act.StartWindowDrag },
  { event = { Drag = { streak = 1, button = 'Left' } },   mods = 'SUPER',      action = act.StartWindowDrag },

  -- Ctrl+wheel = previous/next tab (like Ctrl+PgUp/PgDn); mouse_reporting=true covers tmux/vim grabbing the mouse
  { event = { Down = { streak = 1, button = { WheelUp = 1 } } },   mods = 'CTRL', action = act.ActivateTabRelative(-1) },
  { event = { Down = { streak = 1, button = { WheelDown = 1 } } }, mods = 'CTRL', action = act.ActivateTabRelative(1) },
  { event = { Down = { streak = 1, button = { WheelUp = 1 } } },   mods = 'CTRL', mouse_reporting = true, action = act.ActivateTabRelative(-1) },
  { event = { Down = { streak = 1, button = { WheelDown = 1 } } }, mods = 'CTRL', mouse_reporting = true, action = act.ActivateTabRelative(1) },
}

return config
