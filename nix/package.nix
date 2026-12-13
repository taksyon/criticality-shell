{
  lib,
  stdenv,
  cmake,
  ninja,
  makeWrapper,
  qt6,
  quickshell,
  material-symbols,
}:
stdenv.mkDerivation {
  pname = "criticality-shell";
  version = "1.0.0";

  src = lib.fileset.toSource {
    root = ./..;
    fileset = lib.fileset.unions [
      ../CMakeLists.txt
      ../plugin
      ../shell.qml
      ../assets
      ../components
      ../config
      ../modules
      ../services
    ];
  };

  nativeBuildInputs = [
    cmake
    ninja
    makeWrapper
  ];
  buildInputs = [
    qt6.qtbase
    qt6.qtdeclarative
  ];

  # the plugin is a library loaded by quickshell, not an app to wrap
  dontWrapQtApps = true;

  cmakeFlags = [
    (lib.cmakeFeature "INSTALL_QMLDIR" qt6.qtbase.qtQmlPrefix)
    (lib.cmakeFeature "INSTALL_QSCONFDIR" "share/criticality-shell")
  ];

  postInstall = ''
    makeWrapper ${lib.getExe quickshell} $out/bin/criticality-shell \
      --prefix QML_IMPORT_PATH : $out/${qt6.qtbase.qtQmlPrefix} \
      --set-default CRITICALITY_ICON_FONT "${material-symbols}/share/fonts/truetype/MaterialSymbolsRounded[FILL,GRAD,opsz,wght].ttf" \
      --add-flags "-p $out/share/criticality-shell"
  '';

  passthru.shellDir = "share/criticality-shell";

  meta = {
    description = "A reactor-control-room status bar for Hyprland, built on Quickshell";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "criticality-shell";
  };
}
