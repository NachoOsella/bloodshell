#!/usr/bin/env bash
# Everything that building needs on Ubuntu 24.04 or Debian 13, and Blood. With --tests, also what the tests need.
set -euo pipefail
cd "$(dirname "$0")/.."
packages=(build-essential clang lld pkg-config python3 shellcheck rpm libwayland-dev libxkbcommon-dev libfreetype-dev
  libharfbuzz-dev libfontconfig-dev libpipewire-0.3-dev libegl-dev libgles-dev libgbm-dev fonts-dejavu)
if [[ ${1:-} == --tests ]]; then
  packages+=(sway grim foot dbus pipewire pipewire-bin wireplumber python3-dbus python3-gi python3-pil imagemagick wl-clipboard libnotify-bin libwayland-bin
    adwaita-icon-theme hicolor-icon-theme xkb-data libgl1-mesa-dri libegl-mesa0)
fi
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_SUSPEND=1 apt-get install -y -qq --no-install-recommends -o Dpkg::Use-Pty=0 "${packages[@]}"
version=$(sed -n 's/^    toolchain: "\(.*\)"/\1/p' workspace.blood)
if [[ ! -x $HOME/.blood/toolchains/v$version/blood ]]; then
  # The installer checks the sums of what it downloads.
  curl -fsSL "https://raw.githubusercontent.com/anomalyco/blood/v$version/tools/install/install.sh" | sh -s -- --version "$version"
fi
