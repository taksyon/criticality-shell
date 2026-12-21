# nix/hyprland-plugin.nix
# criticality-scram, the shell's Hyprland plugin (hyprland-plugin/), built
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
    fileset = lib.fileset.unions [
      ../hyprland-plugin/Makefile
      (lib.fileset.fileFilter (f: f.hasExt "cpp" || f.hasExt "hpp") ../hyprland-plugin)
    ];
  };

  installPhase = ''
    runHook preInstall
    install -Dm755 criticality-scram.so $out/lib/libcriticality-scram.so
    runHook postInstall
  '';

  meta = {
    description = "criticality-shell's SCRAM window close for Hyprland";
    homepage = "https://github.com/taksyon/criticality-shell";
    license = lib.licenses.gpl3Only;
    platforms = lib.platforms.linux;
  };
}
