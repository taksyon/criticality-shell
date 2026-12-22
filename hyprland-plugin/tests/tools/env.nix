# hyprland-plugin/tests/tools/env.nix
# What the tools in this directory take from Nix, all from the pkgs of one
# NixOS configuration, so the compiler, the headers and the Hyprland are
# the ones the plugin is really built with. env.sh is what calls this.
#   nix build --impure --no-link --print-out-paths -f env.nix \
#     --argstr flakeRef REF --argstr host NAME python
#
# flakeRef, host  the flake whose nixosConfigurations.<host>.pkgs has the
#                 Hyprland to build against (as tests/vm/shapes-test.nix).
#                 No default.
# checkout        the checkout whose nix/hyprland-plugin.nix is `plugin`
#                 (default: the one this file is in).
{
  flakeRef,
  host,
  checkout ? toString ../../..,
}:
let
  pkgs = (builtins.getFlake flakeRef).nixosConfigurations.${host}.pkgs;
  inherit (pkgs) lib;
in
{
  # the plugin's own derivation: built by build.sh real and symcheck.sh, and
  # its build environment (nix develop) is where everything else compiles
  plugin = pkgs.callPackage (/. + "${checkout}/nix/hyprland-plugin.nix") { };

  # the Hyprland that derivation builds against
  hyprland = pkgs.hyprland;

  # render.py, refraster.py, compare.py, mutate.py
  python = pkgs.python3.withPackages (ps: [
    ps.numpy
    ps.pillow
    ps.moderngl
    ps.glcontext
  ]);

  glslang = lib.getBin pkgs.glslang;
  clang-tools = pkgs.clang-tools;
  cppcheck = lib.getBin pkgs.cppcheck;
}
