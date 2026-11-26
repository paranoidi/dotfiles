# ~/bin/setup

Machine setup scripts, managed by **chezmoi** (source: `chezmoi source-path`/bin/setup).
Edit the source (`chezmoi edit`, or edit in the source dir) and `chezmoi apply`;
edits made directly under ~/bin/setup are overwritten.

## Layout

- `common/`: useful on any machine, servers included: `enable-zram.sh`,
  `enable-auto-upgrades.sh`. Run them directly on a server.
- `mint/`: Linux Mint Cinnamon desktops/laptops. chezmoi deploys it only where
  `cinnamon` is on PATH (`.chezmoiignore`). Entry point: **`mint/install`**.
  - `cinnamon/`: desktop scripts. `packages.sh` holds the remove/install package lists.
  - `cinnamon/resources/`: files those scripts copy into place (polkit rule, sfx) and
    `shortcuts.dconf`, the keybindings `install` always loads. **GUI shortcut edits are
    reverted on the next install** unless saved into the chezmoi source first:
    `dconf dump /org/cinnamon/desktop/keybindings/ > "$(chezmoi source-path)/bin/setup/mint/cinnamon/resources/shortcuts.dconf"`
  - `system/snapshot-home`: btrfs snapshots of /home (boot + manual, 30-day retention).
    `--install` deploys `/usr/local/sbin/home-snapshot`, the boot unit, a sudoers rule and
    the `~/bin/home-snapshot` wrapper, the stable name callers use (fish
    `_snapshot_home`, `autostart/disk-watch.sh`). Run by `install` only when /home is btrfs.
  - `nvidia/`: NVIDIA / DP display workarounds (background: `~/projects/homelab/mint-desktop.md`).
    `install` runs display-recover on any NVIDIA GPU, the fan curve only on the
    RTX 2070 Super, `nvidia-fix` only when the Odyssey G80SD is connected.
    `display-recover.sh install|uninstall` deploys itself + `nvidia/resources/display-recover/`
    to `/usr/local/lib/display-recover`; re-run after editing either.
- `retired/`: kept for reference, not run by anything. Deployed with `mint/`.
  `scheduler.sh` (sched_ext scx_lavd/bpfland): tried 2026-10, not a success.

## Rules

- `mint/install` runs every Mint step in order, plus `common/`. Each step **must be
  idempotent**: re-running on a configured machine changes nothing. It stops at the first
  failure; fix and re-run. A step whose precondition isn't met yet (Steam never launched,
  applets not configured before first login, hardware absent) warns and skips.
- Goes in `common/` if it makes sense on any box; in `mint/` if it depends on the
  desktop, GPU, monitor or disk layout. One copy only: `mint/install` calls `../common`.
- Scripts find companions relative to their own directory, never by the current working directory.
- If deploying needs root, the script calls sudo itself and the human runs it. Don't run sudo yourself.
