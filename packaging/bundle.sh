#!/usr/bin/env bash
# What is published for each release, in build/dist: a .tar.gz with the binary, a .deb and a .rpm.
#   packaging/bundle.sh [x86_64|aarch64]    without it, for this machine
# The binary starts on any processor of its kind, and with glibc 2.34 or later.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=tools/env.sh
source tools/env.sh
arch=${1:-$(uname -m)}
version=$(sed -n 's/^    version: "\(.*\)"/\1/p' engine/package.blood)
name=bloodshell-$version-linux-$arch
out=$PWD/build/dist
rm -rf "${out:?}/$name"
mkdir -p "$out/$name"
python3 tools/embed.py
target=()
if [[ $arch != "$(uname -m)" ]]; then target=(--target "$arch-unknown-linux-gnu"); fi
(cd engine && BLOOD_CPU=generic BLOOD_NO_RELR=1 blood build --release --lto full "${target[@]}" -o "$out/$name/bloodshell")
bin=$out/$name/bloodshell
info=$(readelf --version-info "$bin")
if readelf -d "$bin" | grep -Fq '(RELR)' || printf '%s\n' "$info" | grep -q 'GLIBC_ABI_'; then
  echo "it has DT_RELR or GLIBC_ABI_* (such as GLIBC_ABI_DT_RELR), and it has to start with 2.34: build with BLOOD_NO_RELR=1" >&2
  exit 1
fi
newest=$(printf '%s\n' "$info" | grep -o 'GLIBC_[0-9][0-9.]*' | sort -uV | tail -n1 || true)
if [[ -z $newest || $(printf '%s\n' GLIBC_2.34 "$newest" | sort -V | tail -n1) != GLIBC_2.34 ]]; then
  echo "it needs ${newest:-no glibc}, and it has to start with 2.34: see engine/csrc/plain.h" >&2
  exit 1
fi
cp README.md LICENSE packaging/bloodshell.service "$out/$name/"
cp vendor/lua/LICENSE "$out/$name/LICENSE.blood"
cp -r examples "$out/$name/"
tar -C "$out" --owner=0 --group=0 --sort=name -czf "$out/$name.tar.gz" "$name"

if command -v dpkg-deb > /dev/null; then
  root=$out/deb
  rm -rf "$root"
  install -Dm755 "$out/$name/bloodshell" "$root/usr/bin/bloodshell"
  install -Dm644 packaging/bloodshell.service "$root/usr/lib/systemd/user/bloodshell.service"
  install -Dm644 LICENSE "$root/usr/share/doc/bloodshell/copyright"
  cat vendor/lua/LICENSE >> "$root/usr/share/doc/bloodshell/copyright"
  cp -r examples "$root/usr/share/doc/bloodshell/"
  mkdir -p "$root/DEBIAN"
  cat > "$root/DEBIAN/control" << END
Package: bloodshell
Version: $version
Architecture: $(case $arch in x86_64) echo amd64 ;; aarch64) echo arm64 ;; esac)
Maintainer: bloodshell <https://github.com/NachoOsella/bloodshell>
Section: x11
Priority: optional
Homepage: https://github.com/NachoOsella/bloodshell
Depends: libc6 (>= 2.34), libwayland-client0 (>= 1.20), libxkbcommon0, libfontconfig1, libfreetype6, libharfbuzz0b
Recommends: libpipewire-0.3-0t64 | libpipewire-0.3-0, libwayland-egl1, libegl1, libgles2, libgbm1, libpam0g, libvulkan1, curl
Suggests: upower, power-profiles-daemon, bluez, network-manager | iwd, polkitd
Description: bars, menus, notifications and overlays for Wayland, written in Lua
 For Hyprland, Sway, niri and any compositor with wlr-layer-shell. The config
 reloads on save. "bloodshell doctor" tells what is missing on this machine.
END
  dpkg-deb --root-owner-group --build "$root" "$out/bloodshell_${version}_$(sed -n 's/^Architecture: //p' "$root/DEBIAN/control").deb"
  rm -rf "$root"
fi
if command -v rpmbuild > /dev/null; then
  rpmbuild -bb --quiet --target "$arch" --define "_topdir $out/rpm" --define "_sourcedir $out" --define "version_ $version" \
    --define "_rpmdir $out" --define "_build_name_fmt %%{NAME}-%%{VERSION}-%%{RELEASE}.%%{ARCH}.rpm" packaging/bloodshell.spec
  rm -rf "$out/rpm"
fi
rm -rf "${out:?}/$name"
ls -l "$out"
