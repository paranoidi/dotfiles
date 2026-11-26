#!/usr/bin/env bash
set -euo pipefail

AUTO_UPGRADES_CONF="/etc/apt/apt.conf.d/20auto-upgrades"
EXTRA_ORIGINS_CONF="/etc/apt/apt.conf.d/52unattended-upgrades-extra-origins"

 die() {
  echo "error: $*" >&2
  exit 1
}

info() {
  echo "==> $*"
}

as_root() {
  if [[ "${EUID}" -eq 0 ]]; then
    "$@"
  else
    command -v sudo >/dev/null 2>&1 || die "sudo is required when not running as root"
    sudo "$@"
  fi
}

require_apt_unattended_upgrades() {
  command -v apt-get >/dev/null 2>&1 || die "apt-get is required"
  command -v apt-cache >/dev/null 2>&1 || die "apt-cache is required"
  command -v dpkg-query >/dev/null 2>&1 || die "dpkg-query is required"

  apt-cache show unattended-upgrades >/dev/null 2>&1 || die "unattended-upgrades is not available from configured APT sources"
}

install_unattended_upgrades() {
  if dpkg-query -W -f='${Status}' unattended-upgrades 2>/dev/null | grep -q "install ok installed"; then
    info "unattended-upgrades is already installed"
    return
  fi

  info "installing unattended-upgrades"
  as_root apt-get update
  as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y unattended-upgrades
}

# write_conf <path>: install stdin as <path> unless identical (idempotent; backs up a differing file).
write_conf() {
  local conf="$1" desired backup
  desired="$(mktemp)"
  cat >"${desired}"

  if [[ -f "${conf}" ]] && cmp -s "${desired}" "${conf}"; then
    info "${conf} is already configured"
    rm -f "${desired}"
    return
  fi

  if [[ -f "${conf}" ]]; then
    backup="${conf}.bak.$(date +%Y%m%d%H%M%S)"
    info "backing up existing ${conf} to ${backup}"
    as_root cp --archive "${conf}" "${backup}"
  fi

  info "configuring ${conf}"
  as_root install -m 0644 "${desired}" "${conf}"
  rm -f "${desired}"
}

write_auto_upgrades_config() {
  write_conf "${AUTO_UPGRADES_CONF}" <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Download-Upgradeable-Packages "1";
APT::Periodic::AutocleanInterval "7";
APT::Periodic::Unattended-Upgrade "1";
EOF
}

# Third-party repos whose updates unattended-upgrades may install. Matched by host:
# Mozilla's Release "Origin" is an internal namespace string. Inert where the repo
# isn't configured (servers), so it is safe on every machine.
write_extra_origins_config() {
  write_conf "${EXTRA_ORIGINS_CONF}" <<'EOF'
Unattended-Upgrade::Origins-Pattern {
        "site=packages.mozilla.org";
};
EOF
}

timer_exists() {
  local timer="$1"

  systemctl list-unit-files --type=timer --no-legend --no-pager "${timer}" 2>/dev/null \
    | awk '{print $1}' \
    | grep -Fxq "${timer}"
}

enable_apt_timers() {
  command -v systemctl >/dev/null 2>&1 || {
    info "systemctl is not available; skipping timer enablement"
    return
  }

  for timer in apt-daily.timer apt-daily-upgrade.timer; do
    if timer_exists "${timer}"; then
      info "ensuring ${timer} is enabled"
      as_root systemctl enable --now "${timer}"
    else
      info "${timer} is not available; skipping"
    fi
  done
}

main() {
  require_apt_unattended_upgrades
  install_unattended_upgrades
  write_auto_upgrades_config
  write_extra_origins_config
  enable_apt_timers
  info "automatic unattended upgrades are configured"
}

main "$@"
