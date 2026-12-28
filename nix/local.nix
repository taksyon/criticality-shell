# nix/local.nix
# package.nix, built from this checkout instead of the GitHub release:
#   pkgs.callPackage ./nix/local.nix { }
{ callPackage, lib }:

(callPackage ./package.nix { }).overrideAttrs {
  src = lib.fileset.toSource {
    root = ./..;
    fileset = lib.fileset.unions [
      ../CMakeLists.txt
      ../plugin
      ../helper
      ../shell.qml
      ../apps
      ../assets
      ../components
      ../config
      # (not its VM suite, which the package has no use for)
      (lib.fileset.difference ../hypr ../hypr/tests)
      ../modules
      ../services
      ../tools/gen-schemes.py
      ../docs/crit-shell.txt
      ../packaging/criticality-reader.desktop
      ../packaging/criticality-soundtrim.desktop
      ../packaging/criticality.portal
      ../packaging/criticality-portal.service.in
    ];
  };
}
