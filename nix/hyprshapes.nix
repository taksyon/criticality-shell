# nix/hyprshapes.nix
# hyprshapes, the Hyprland plugin that gives windows their shapes
# (github.com/taksyon/hyprshapes), built against the `hyprland` it is
# given, as hyprland-plugin.nix is: it only loads into that exact Hyprland.
#   pkgs.callPackage ./nix/hyprshapes.nix { }
# The commit is pinned here, so that a config which imports these files from
# a checkout or a submodule, and never sees flake.nix's inputs, needs
# nothing more. The flake passes its own input as `hyprshapesSource`. A new
# version: this rev and hash, and `nix flake update hyprshapes` to the same
# commit (check_window_shapes.py holds the two together).
{
  lib,
  hyprlandPlugins,
  hyprland,
  fetchFromGitHub,
  # (not `src`: callPackage would fill that in with a package of that name)
  hyprshapesSource ? fetchFromGitHub {
    owner = "taksyon";
    repo = "hyprshapes";
    rev = "f47936e8ff88d9a885291e13adfa131a2cba47c9";
    hash = "sha256-XKgAoxLrJmNWGM9b0maFMavqV2WgbS0QHFzj4hER4GE=";
  },
}:

hyprlandPlugins.mkHyprlandPlugin {
  pluginName = "hyprshapes";
  inherit hyprland;
  src = hyprshapesSource;
  version = "1.0.0";

  # (its own nix/package.nix does the same; reading that out of the source
  # would be a build in the middle of an evaluation)
  installPhase = ''
    runHook preInstall
    install -Dm755 hyprshapes.so $out/lib/libhyprshapes.so
    install -Dm644 lua/hyprshapes.lua $out/share/hyprshapes/hyprshapes.lua
    runHook postInstall
  '';

  meta = {
    description = "Hyprland plugin: shaped windows, with borders, shadows and pointer pass-through along any outline";
    homepage = "https://github.com/taksyon/hyprshapes";
    license = lib.licenses.gpl3Only;
    platforms = lib.platforms.linux;
  };
}
