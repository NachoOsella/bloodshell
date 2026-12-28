#!/usr/bin/env bash
set -euo pipefail

fail() { printf 'bloodshell installer: %s\n' "$*" >&2; exit 1; }

# Run only after Bash has read the whole installer, including when piped from curl.
main() {
  [[ $EUID != 0 ]] || fail 'Run as your desktop user, without sudo. The package manager will use sudo.'
  [[ $(uname -s) == Linux ]] || fail 'Linux is required.'

  local arch deb_arch
  arch=$(uname -m)
  case $arch in
    x86_64) deb_arch=amd64 ;;
    aarch64) deb_arch=arm64 ;;
    *) fail "Unsupported architecture: $arch (expected x86_64 or aarch64)." ;;
  esac

  local repo=https://github.com/NachoOsella/bloodshell
  local ID
  # shellcheck disable=SC1091
  source /etc/os-release
  case ${ID:-} in
    arch | debian | ubuntu | fedora | opensuse*) ;;
    *) fail "No automatic install for ${ID:-this distribution}. See $repo/blob/main/docs/getting-started.md#install" ;;
  esac
  command -v sudo > /dev/null || fail 'sudo is required to install the system package.'

  local -a curl_opts=(--fail --silent --show-error --proto '=https')
  local latest version release package
  latest=$(curl "${curl_opts[@]}" --output /dev/null --write-out '%{redirect_url}' "$repo/releases/latest")
  version=${latest#"$repo/releases/tag/v"}
  [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail 'Could not determine the latest release version.'
  release=$repo/releases/download/v$version

  tmp=$(mktemp -d)
  trap 'rm -r -- "$tmp"' EXIT
  cd "$tmp"
  if [[ $ID == arch ]]; then
    # The release PKGBUILD already has checksums for both architectures.
    curl "${curl_opts[@]}" --location --output PKGBUILD "$release/PKGBUILD"
    sudo pacman -S --needed --noconfirm base-devel
    makepkg --syncdeps --install --noconfirm
  else
    case $ID in
      debian | ubuntu) package=bloodshell_${version}_${deb_arch}.deb ;;
      *) package=bloodshell-${version}-1.${arch}.rpm ;;
    esac
    curl "${curl_opts[@]}" --location --output SHA256SUMS "$release/SHA256SUMS"
    curl "${curl_opts[@]}" --location --output "$package" "$release/$package"
    awk -v name="$package" '$2 == name { print }' SHA256SUMS | sha256sum --check --strict || fail 'Package checksum failed.'
    case $ID in
      debian | ubuntu)
        # apt downloads as _apt, which must be able to read the local package too.
        chmod a+rx "$tmp"
        chmod a+r "$package"
        sudo apt-get update
        sudo apt-get install -y "./$package"
        ;;
      fedora) sudo dnf install -y "./$package" ;;
      opensuse*) sudo zypper --non-interactive install --allow-unsigned-rpm "./$package" ;;
    esac
  fi

  local config=${XDG_CONFIG_HOME:-$HOME/.config}/bloodshell
  if [[ ! -e $config/init.lua && ! -L $config/init.lua ]]; then /usr/bin/bloodshell new "$config"; fi
  printf '\nStart bloodshell in your Wayland session with: bloodshell run\n'
}

main "$@"
