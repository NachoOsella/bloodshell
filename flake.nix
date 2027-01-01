{
  description = "Bars, menus, notifications and overlays for Wayland, written in Lua";
  inputs.nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.xz";

  outputs = { self, nixpkgs }:
    let
      each = f: nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (system: f nixpkgs.legacyPackages.${system});
    in {
      packages = each (pkgs: rec {
        bloodshell = pkgs.callPackage ./packaging/package.nix { };
        default = bloodshell;
      });
      # programs.bloodshell.enable = true; in NixOS.
      nixosModules.default = { config, lib, pkgs, ... }: {
        options.programs.bloodshell.enable = lib.mkEnableOption "bloodshell, and what its services read";
        config = lib.mkIf config.programs.bloodshell.enable {
          environment.systemPackages = [ self.packages.${pkgs.stdenv.hostPlatform.system}.default ];
          systemd.packages = [ self.packages.${pkgs.stdenv.hostPlatform.system}.default ];
          services.upower.enable = lib.mkDefault true;
          # Mesa and the Vulkan/EGL drivers live in /run/opengl-driver only when graphics are enabled.
          hardware.graphics.enable = lib.mkDefault true;
        };
      };
    };
}
