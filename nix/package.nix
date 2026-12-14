{
  lib,
  stdenv,
  cmake,
  ninja,
  makeWrapper,
  pkg-config,
  pipewire,
  qt6,
  quickshell,
  material-symbols,
  dejavu_fonts,
  noto-fonts-color-emoji,
  brightnessctl,
  wl-clipboard,
  libnotify,
  satty,
  wf-recorder,
  slurp,
  xdg-user-dirs,
  util-linux,
  pulseaudio,
  coreutils,
  findutils,
  bash,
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
    pkg-config
  ];
  buildInputs = [
    qt6.qtbase
    qt6.qtdeclarative
    # the media page's level meters capture the output's monitor
    pipewire
  ];

  # the plugin is a library loaded by quickshell, not an app to wrap
  dontWrapQtApps = true;

  cmakeFlags = [
    (lib.cmakeFeature "INSTALL_QMLDIR" qt6.qtbase.qtQmlPrefix)
    (lib.cmakeFeature "INSTALL_QSCONFDIR" "share/criticality-shell")
  ];

  postInstall = ''
    # Qt 6 puts QML2_IMPORT_PATH ahead of QML_IMPORT_PATH, and NixOS sessions
    # set it to the profiles' qml dirs: prefix both, or an installed copy of
    # the plugin from another build wins over this one
    makeWrapper ${lib.getExe quickshell} $out/bin/crit-shell \
      --prefix QML_IMPORT_PATH : $out/${qt6.qtbase.qtQmlPrefix} \
      --prefix QML2_IMPORT_PATH : $out/${qt6.qtbase.qtQmlPrefix} \
      --suffix PATH : ${
        lib.makeBinPath [
          brightnessctl
          wl-clipboard
          libnotify
          satty
          # screen recording: the recorder, the region picker, the videos
          # directory, pactl to mix sound and mic; rfkill for airplane mode
          wf-recorder
          slurp
          xdg-user-dirs
          pulseaudio
          util-linux
          # the wallpaper bank (find) and scheme swatches (cat)
          coreutils
          findutils
          bash
        ]
      } \
      --set-default CRITICALITY_MONO_FONT_DIR "${dejavu_fonts}/share/fonts/truetype" \
      --set-default CRITICALITY_SANS_FONT "${dejavu_fonts}/share/fonts/truetype/DejaVuSans.ttf" \
      --set-default CRITICALITY_EMOJI_FONT "${noto-fonts-color-emoji}/share/fonts/noto/NotoColorEmoji.ttf" \
      --set-default CRITICALITY_ICON_FONT "${material-symbols}/share/fonts/truetype/MaterialSymbolsSharp[FILL,GRAD,opsz,wght].ttf" \
      --add-flags "-p $out/share/criticality-shell"
  '';

  passthru.shellDir = "share/criticality-shell";

  meta = {
    description = "A reactor-control-room status bar for Hyprland, built on Quickshell";
    license = lib.licenses.gpl3Only;
    platforms = lib.platforms.linux;
    mainProgram = "crit-shell";
  };
}
