# For Fedora and openSUSE, from the published binary: packaging/bundle.sh makes the .rpm.
%{!?version_: %global version_ 0.2.1}
%global debug_package %{nil}
%global __strip /bin/true
%global __brp_strip /bin/true

Name:           bloodshell
Version:        %{version_}
Release:        1
Summary:        Bars, menus, notifications and overlays for Wayland, written in Lua
License:        MIT
URL:            https://github.com/NachoOsella/bloodshell
Source0:        %{url}/releases/download/v%{version}/bloodshell-%{version}-linux-%{_target_cpu}.tar.gz
ExclusiveArch:  x86_64 aarch64
# The ones that are opened with dlopen; the rest are found by rpm.
Requires:       libfontconfig.so.1()(64bit)
Requires:       libfreetype.so.6()(64bit)
Requires:       libharfbuzz.so.0()(64bit)
# wl_proxy_marshal_flags needs libwayland-client >= 1.20.
Requires:       (libwayland-client >= 1.20 or libwayland-client0 >= 1.20)
Recommends:     libpipewire-0.3.so.0()(64bit)
Recommends:     libpam.so.0()(64bit)
Recommends:     libvulkan.so.1()(64bit)
Recommends:     libEGL.so.1()(64bit)
Recommends:     libGLESv2.so.2()(64bit)
Recommends:     libwayland-egl.so.1()(64bit)
Recommends:     libgbm.so.1()(64bit)
Recommends:     curl

%description
For Hyprland, Sway, niri and any compositor with wlr-layer-shell. The config reloads on save, and
"bloodshell doctor" tells what is missing on this machine.

%prep
%setup -q -n bloodshell-%{version}-linux-%{_target_cpu}

%install
install -Dm755 bloodshell %{buildroot}/usr/bin/bloodshell
install -Dm644 bloodshell.service %{buildroot}/usr/lib/systemd/user/bloodshell.service

%files
%license LICENSE LICENSE.blood
%doc README.md examples
/usr/bin/bloodshell
/usr/lib/systemd/user/bloodshell.service
