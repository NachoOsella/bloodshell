# shellcheck shell=bash
# What a build needs from this machine: `source tools/env.sh`, from the root of the repository. Every distribution puts
# the headers somewhere else. Blood does not ask pkg-config, and hides from the C compiler the variables that would say
# it, so what those folders have is copied into one of the package. It does not follow links either.
export PATH="$HOME/.blood/bin:$PATH"
# What package.lock names is downloaded the first time.
blood pkg fetch --offline > /dev/null 2>&1 || blood pkg fetch
bs_need=(wayland-client xkbcommon freetype2 harfbuzz fontconfig libpipewire-0.3 egl glesv2)
if ! bs_wrong=$(pkg-config --exists --print-errors "${bs_need[@]}" 2>&1); then
  printf '%s\nThe packages to install are in docs/getting-started.md\n' "$bs_wrong" >&2
  exit 1
fi
# Without gbm it still builds: it is another way to share a buffer with the card.
if pkg-config --exists gbm; then bs_need+=(gbm); fi
bs_flags=$(PKG_CONFIG_ALLOW_SYSTEM_CFLAGS=1 pkg-config --cflags-only-I "${bs_need[@]}")
bs_from="$bs_flags $(pkg-config --modversion "${bs_need[@]}" | tr '\n' ' ')"
if [[ $(cat engine/csrc/system/.from 2> /dev/null) != "$bs_from" ]]; then
  rm -rf engine/csrc/system && mkdir -p engine/csrc/system
  for bs_dir in $bs_flags; do
    bs_dir=${bs_dir#-I}
    # The compiler already looks there.
    if [[ ${bs_dir%/} == /usr/include ]]; then continue; fi
    for bs_file in "$bs_dir"/*; do
      if [[ ! -e engine/csrc/system/${bs_file##*/} ]]; then cp -rL "$bs_file" engine/csrc/system/; fi
    done
  done
  printf '%s\n' "$bs_from" > engine/csrc/system/.from
fi
# In Nix the libraries are not where the linker looks either.
bs_dir=$(pkg-config --libs-only-L "${bs_need[@]}" | tr ' ' '\n' | sed -n 's/^-L//p' | sort -u | paste -sd:)
if [[ -n $bs_dir ]]; then export LIBRARY_PATH="$bs_dir${LIBRARY_PATH:+:$LIBRARY_PATH}"; fi
unset bs_need bs_wrong bs_flags bs_from bs_dir bs_file
