#!/usr/bin/env bash
# Install Docker Sandboxes (sbx). Uses the Ubuntu repo: get.docker.com picks Debian
# on Linux Mint, and the Debian repo has no docker-sbx.
set -euo pipefail

# Drop the wrong repo that get.docker.com writes on Mint
sudo rm -f /etc/apt/sources.list.d/docker.list

sudo apt-get update
sudo apt-get install -y ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null <<SRC
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
SRC

sudo apt-get update
sudo apt-get install -y docker-sbx
