# flake.nix
{
  description = "Criticality: a reactor-control-room status bar for Hyprland, built on Quickshell";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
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
      });

      formatter = forAll (pkgs: pkgs.nixfmt);
    };
}
