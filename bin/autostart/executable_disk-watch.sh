#!/usr/bin/env bash
# Low disk space alert for / and $HOME.
# Below WARN_GB: desktop notification, prune snapshots, then notify the space now available.
# Below CRIT_GB: spoken by Home Assistant (MQTT desktop/disk_low -> pyscript desktop.py).
# Each fires once per episode; all re-arm once free space is back above WARN_GB.
# Runs on every chezmoi machine: no MQTT credentials -> no speech, no snapshot helper -> no prune.
set -uo pipefail

WARN_GB=${WARN_GB:-20}
CRIT_GB=${CRIT_GB:-10}
INTERVAL=${INTERVAL:-20}
PRUNE_CMD=${PRUNE_CMD:-$HOME/bin/home-snapshot}   # wrapper from mint/system/snapshot-home --install

MQTT_ENV=${MQTT_ENV:-$HOME/.config/claude-usage-mqtt.env}   # MQTT_USER, MQTT_PASS
[[ -r $MQTT_ENV ]] && . "$MQTT_ENV"

free_kb() { df -Pk / "$HOME" | awk 'NR>1 && (m=="" || $4+0<m) {m=$4+0} END {print m}'; }
toast() { DISPLAY="${DISPLAY:-:0}" timeout 10 notify-send -u critical -t 0 "$1" "$2"; }

prune() {
  local title="Snapshots pruned" kb
  timeout 1500 "$PRUNE_CMD" --prune || title="Snapshot pruning FAILED"
  kb=$(free_kb)
  toast "$title" "$((kb / 1048576)) GiB available"
}

warned=false pruned=false spoken=false
while true; do
  free=$(free_kb)
  if [[ ! $free =~ ^[0-9]+$ ]]; then
    echo "disk-watch: df failed" >&2
  elif (( free >= WARN_GB * 1048576 )); then
    warned=false pruned=false spoken=false
  else
    gb=$((free / 1048576))
    # Speech first: it must not wait for the prune or a stuck desktop.
    if (( free < CRIT_GB * 1048576 )) && ! $spoken && [[ -n ${MQTT_USER:-} ]]; then
      timeout 10 mosquitto_pub -h hass -u "$MQTT_USER" -P "$MQTT_PASS" \
        -q 1 -t desktop/disk_low -m "$gb" && spoken=true
    fi
    if ! $pruned && [[ -x $PRUNE_CMD && -x /usr/local/sbin/home-snapshot ]]; then
      prune &          # background: keep checking for CRIT_GB meanwhile
      pruned=true
    fi
    if ! $warned; then
      toast "Disk space low" "$gb GiB free" && warned=true
    fi
  fi
  sleep "$INTERVAL"
done
