# flake.nix
# The shell's package, its two Hyprland plugins, the NixOS and Home Manager
# modules, and the rig's shell.
{
  description = "Criticality: a reactor-control-room status bar for Hyprland, built on Quickshell";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  # the Hyprland plugin that gives windows their shapes; the same commit as
  # nix/hyprshapes.nix pins for configs that don't see these inputs
  inputs.hyprshapes = {
    url = "github:taksyon/hyprshapes";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      nixpkgs,
      hyprshapes,
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAll (pkgs: {
        default = pkgs.callPackage ./nix/local.nix { };
        # the shell's Hyprland plugin (SCRAM close, focus and palm guards)
        # and hyprshapes (window shapes); each loads only into the Hyprland
        # it was built against, so a NixOS config should build them from
        # its own pkgs
        # (the Home Manager module does: hyprland.plugin.enable)
        hyprland-plugin = pkgs.callPackage ./nix/hyprland-plugin.nix { };
        hyprshapes = pkgs.callPackage ./nix/hyprshapes.nix { hyprshapesSource = hyprshapes; };
      });

      homeManagerModules.default = import ./nix/hm-module.nix self;
      nixosModules.default = import ./nix/nixos-module.nix self;

      devShells = forAll (pkgs: {
        # `cmake -B build -G Ninja && cmake --build build`, then
        # `QML_IMPORT_PATH=build/qml quickshell -p .`
        default = pkgs.mkShell {
          inputsFrom = [ self.packages.${pkgs.stdenv.hostPlatform.system}.default ];
          packages = [
            pkgs.quickshell
            pkgs.qt6.qtdeclarative # qmlls, qmllint, qmlformat
          ];
        };
        # the test rig's programs (headless sway, grim, wtype, a private
        # dbus-daemon, qmllint): `nix develop .#rig`
        rig = pkgs.mkShell {
          packages = [ (pkgs.callPackage ./nix/rig.nix { }) ];
        };
      });

      formatter = forAll (pkgs: pkgs.nixfmt);
    };
}
