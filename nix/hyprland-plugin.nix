# nix/hyprland-plugin.nix
# criticality-scram, the shell's Hyprland plugin (hyprland-plugin/: the SCRAM
# close, focus and palm guards; window shapes are hyprshapes.nix), built
# from this checkout against the `hyprland` it is given: it only loads into
# that exact Hyprland, so build it with the pkgs the session's comes from.
#   pkgs.callPackage ./nix/hyprland-plugin.nix { }
# A Hyprland from elsewhere (its own flake, say): .override { hyprland = ...; }
{
  lib,
  hyprlandPlugins,
  hyprland,
}:

hyprlandPlugins.mkHyprlandPlugin {
  pluginName = "criticality-scram";
  inherit hyprland;
  version = "1.0.0";

  src = lib.fileset.toSource {
    root = ../hyprland-plugin;
    # the unit tests (tests/) are plain C++ run on their own, not built here
    fileset = lib.fileset.difference (lib.fileset.unions [
      ../hyprland-plugin/Makefile
      (lib.fileset.fileFilter (f: f.hasExt "cpp" || f.hasExt "hpp") ../hyprland-plugin)
    ]) ../hyprland-plugin/tests;
  };

  installPhase = ''
    runHook preInstall
    install -Dm755 criticality-scram.so $out/lib/libcriticality-scram.so
    runHook postInstall
  '';

  meta = {
    description = "criticality-shell's Hyprland plugin: SCRAM window close, focus and palm guards";
    homepage = "https://github.com/taksyon/criticality-shell";
    license = lib.licenses.gpl3Only;
    platforms = lib.platforms.linux;
  };
}
