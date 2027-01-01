# nix/local.nix
# package.nix, built from this checkout instead of the GitHub release:
#   pkgs.callPackage ./nix/local.nix { }
# In two parts, for the time it takes: the C++ (the plugin and the helper
# programs) is a package of its own, which a change to the QML leaves as it
# was, and the shell takes it in built.
{ callPackage, lib }:

let
  whole = callPackage ./package.nix { };
  sources =
    paths:
    lib.fileset.toSource {
      root = ./..;
      fileset = lib.fileset.unions paths;
    };

  plugin = whole.overrideAttrs (old: {
    pname = "criticality-plugin";
    src = sources [
      ../CMakeLists.txt
      (lib.fileset.difference ../plugin ../plugin/compile-qml.cmake)
      ../helper
      ../packaging/criticality.portal
      ../packaging/criticality-portal.service.in
    ];
    cmakeFlags = old.cmakeFlags ++ [ (lib.cmakeBool "INSTALL_SHELL" false) ];
    postInstall = "";
    meta = removeAttrs old.meta [ "mainProgram" ] // {
      description = "The C++ of criticality-shell: its QML plugin and helper programs";
    };
  });
in
whole.overrideAttrs (old: {
  src = sources [
    ../CMakeLists.txt
    ../plugin/compile-qml.cmake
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
    ../packaging/criticality-pictures.desktop
  ];
  cmakeFlags = old.cmakeFlags ++ [ (lib.cmakeBool "BUILD_PLUGIN" false) ];
  # (copied, not linked: the plugin looks for the compiled QML beside itself,
  # and the portal's D-Bus file names the relay by its path)
  postInstall = ''
    cp -r --no-preserve=ownership ${plugin}/. $out/
    chmod -R u+w $out
    substituteInPlace $out/share/dbus-1/services/*.service --replace-fail ${plugin} $out
  ''
  + old.postInstall;
  passthru = old.passthru // {
    inherit plugin;
  };
})
