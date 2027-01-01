# nix/package.nix
# Written as it would sit in nixpkgs (pkgs/by-name/cr/criticality-shell/
# package.nix): it builds the tagged release from GitHub. nix/local.nix
# builds this checkout with it instead (the flake, and anyone importing the
# repo directly).
{
  lib,
  stdenv,
  fetchFromGitHub,
  cmake,
  ninja,
  makeWrapper,
  pkg-config,
  pipewire,
  qt6,
  wayland,
  wayland-scanner,
  libxkbcommon,
  libvterm-neovim,
  libzip,
  kdePackages,
  quickshell,
  material-symbols,
  dejavu_fonts,
  stix-two,
  nerd-fonts,
  noto-fonts-color-emoji,
  brightnessctl,
  bc,
  wl-clipboard,
  libnotify,
  cliphist,
  hyprpicker,
  hyprsunset,
  git,
  tesseract,
  wf-recorder,
  gpu-screen-recorder,
  ffmpeg-headless,
  slurp,
  grim,
  zbar,
  qrencode,
  curl,
  glib,
  dconf,
  python3,
  xdg-user-dirs,
  util-linux,
  getent,
  whisper-cpp,
  pciutils,
  poppler-utils,
  pulseaudio,
  coreutils,
  findutils,
  bash,
  procps,
  gawk,
  gnugrep,
  udisks,
  libarchive,
  ddcutil,
  systemd,
  libinput,
  openssh,
  alsa-lib,
  runtimeShell,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "criticality-shell";
  version = "0.10.0";

  src = fetchFromGitHub {
    owner = "taksyon";
    repo = "criticality-shell";
    tag = "v${finalAttrs.version}";
    # filled in once the tag exists: build it, and take the hash from the
    # mismatch error
    hash = lib.fakeHash;
  };

  nativeBuildInputs = [
    cmake
    ninja
    makeWrapper
    pkg-config
    # the on-screen keyboard's protocol bindings
    wayland-scanner
  ];
  buildInputs = [
    qt6.qtbase
    qt6.qtdeclarative
    # the media page's level meters capture the output's monitor
    pipewire
    # the on-screen keyboard: its keymap, and the Wayland protocols
    libxkbcommon
    wayland
    # the terminal tray's screen (the pty and the drawing are the plugin's)
    libvterm-neovim
    # the spreadsheet's Excel files (a zip of XML)
    libzip
    # the text editor's syntax colours (KSyntaxHighlighting's definitions,
    # coloured by the plugin from the shell's scheme)
    kdePackages.syntax-highlighting
    # the port map: the headphone jack's events, and udev's
    alsa-lib
    systemd
  ];

  # the plugin is a library loaded by quickshell, not an app to wrap
  dontWrapQtApps = true;

  cmakeFlags = [
    (lib.cmakeFeature "INSTALL_QMLDIR" qt6.qtbase.qtQmlPrefix)
    (lib.cmakeFeature "INSTALL_QSCONFDIR" "share/criticality-shell")
    # several sources to a compiler run (plugin/CMakeLists.txt)
    (lib.cmakeBool "CMAKE_UNITY_BUILD" true)
  ];

  # (qtimageformats: WebP, which the shift log's pictures are kept as,
  # read and written)
  postInstall = ''
    # Qt 6 puts QML2_IMPORT_PATH ahead of QML_IMPORT_PATH, and NixOS sessions
    # set it to the profiles' qml dirs: prefix both, or an installed copy of
    # the plugin from another build wins over this one
    makeWrapper ${lib.getExe quickshell} $out/bin/crit-shell \
      --prefix QML_IMPORT_PATH : $out/${qt6.qtbase.qtQmlPrefix} \
      --prefix QML2_IMPORT_PATH : $out/${qt6.qtbase.qtQmlPrefix} \
      --suffix QML_IMPORT_PATH : ${qt6.qtmultimedia}/${qt6.qtbase.qtQmlPrefix} \
      --suffix QML2_IMPORT_PATH : ${qt6.qtmultimedia}/${qt6.qtbase.qtQmlPrefix} \
      --suffix QT_PLUGIN_PATH : ${qt6.qtmultimedia}/${qt6.qtbase.qtPluginPrefix} \
      --suffix QT_PLUGIN_PATH : ${qt6.qtimageformats}/${qt6.qtbase.qtPluginPrefix} \
      --suffix PATH : ${
        lib.makeBinPath [
          brightnessctl
          wl-clipboard
          # the calculator's sums
          bc
          libnotify
          # the tool rack: the clipboard history, the colour pick, and the
          # text grab (English; a tesseract earlier on PATH wins, for more)
          cliphist
          hyprpicker
          (tesseract.override { enableLanguages = [ "eng" ]; })
          # screen recording: the recorder, the region picker, the videos
          # directory, pactl to mix sound and mic; rfkill for airplane mode
          wf-recorder
          slurp
          # a single window, through the screen-share portal (no privilege:
          # its KMS capture, which needs one, is never used)
          gpu-screen-recorder
          # the trimmer's cuts and its strip of frames (the video itself is
          # played by Qt Multimedia, on the import and plugin paths above)
          ffmpeg-headless
          # the tool rack's QR read (a region shot read by zbarimg) and
          # QR make; the calendar's subscriptions (curl); the file
          # manager's open with (gio mime)
          grim
          zbar
          qrencode
          curl
          glib
          xdg-user-dirs
          # GTK's light or dark preference and its themes (colours.apps)
          dconf
          pulseaudio
          util-linux
          # the operator page's hardware list (lspci; lscpu is util-linux)
          pciutils
          # records room, the PDF reader (pdfinfo, pdftocairo,
          # pdftotext)
          poppler-utils
          # the wallpaper bank (find) and scheme swatches (cat)
          coreutils
          findutils
          bash
          # the drive panel's passphrase unlock (the rest is busctl)
          udisks
          # the file manager's archives: extract and compress (bsdtar)
          libarchive
          # the night light; the update status (git, pgrep, awk)
          hyprsunset
          git
          procps
          gawk
          # external screens' brightness (DDC/CI); the tablet-mode switch
          ddcutil
          libinput
          # the effluent monitor's host names (getent)
          getent
          # the assistant's dictation (whisper-cli; the model is the
          # user's to fetch: assistant.dictation names it)
          whisper-cpp
          # the assistant's claude in a scope of its own (systemd-run:
          # services/assistant-host.py; the session's own comes first)
          systemd
        ]
      } \
      --set-default CRITICALITY_PYTHON "${python3.withPackages (ps: [ ps.pillow ])}/bin/python3" \
      --set-default CRITICALITY_FONT_DIR "${nerd-fonts.hack}/share/fonts/truetype/NerdFonts/Hack" \
      --set-default CRITICALITY_SYMBOL_FONT "${dejavu_fonts}/share/fonts/truetype/DejaVuSans.ttf" \
      --set-default CRITICALITY_MATH_FONT "${stix-two}/share/fonts/opentype/STIXTwoMath-Regular.otf" \
      --set-default CRITICALITY_EMOJI_FONT "${noto-fonts-color-emoji}/share/fonts/noto/NotoColorEmoji.ttf" \
      --set-default CRITICALITY_ICON_FONT "${material-symbols}/share/fonts/truetype/MaterialSymbolsSharp[FILL,GRAD,opsz,wght].ttf"

    # `crit-shell help` (and --help, -h) prints the shell's own page, which
    # is also crit-shell(1); `crit-shell read FILE` opens a file in the
    # document reader of the running shell (from where it was called: the
    # shell's own folder is not the caller's), which is what the reader's
    # .desktop entry runs; `crit-shell soundtrim FILE` the same in the
    # sound trimmer and `crit-shell picture FILE` in the picture viewer;
    # `crit-shell app NAME ...` is Quickshell on an
    # app's root of its own (apps/NAME, docs/dev/app-processes.md), which
    # the shell starts itself; `crit-shell standins` is what holds the
    # windows' places over a restart (hypr/standins), which hypr/restart.sh
    # starts; anything else goes to Quickshell on the shell.
    # CRITICALITY_COMMAND is this very command, for the shell to run
    install -Dm644 ../docs/crit-shell.txt $out/share/doc/criticality-shell/crit-shell.txt
    mkdir -p $out/libexec $out/share/man/man1
    mv $out/bin/crit-shell $out/libexec/crit-shell
    cat > $out/bin/crit-shell <<EOF
    #!${runtimeShell}
    export CRITICALITY_COMMAND=$out/bin/crit-shell
    case \$1 in
      help | --help | -h) exec cat $out/share/doc/criticality-shell/crit-shell.txt ;;
      --quickshell-help) shift; exec $out/libexec/crit-shell --help "\$@" ;;
      read)
        f=\''${2:-}
        case \$f in "" | /* | file:*) ;; *) f=\$PWD/\$f ;; esac
        exec $out/libexec/crit-shell -p $out/share/criticality-shell ipc call reader file "\$f" ;;
      soundtrim)
        f=\''${2:-}
        case \$f in "" | /* | file:*) ;; *) f=\$PWD/\$f ;; esac
        exec $out/libexec/crit-shell -p $out/share/criticality-shell ipc call instruments soundtrimfile "\$f" ;;
      picture)
        f=\''${2:-}
        case \$f in "" | /* | file:*) ;; *) f=\$PWD/\$f ;; esac
        exec $out/libexec/crit-shell -p $out/share/criticality-shell ipc call pictures open "\$f" ;;
      app)
        a=\''${2:-}
        case \$a in "" | *[!a-z0-9-]*) echo "crit-shell app NAME [...]" >&2; exit 2 ;; esac
        [ -f "$out/share/criticality-shell/apps/\$a/shell.qml" ] || { echo "crit-shell: no app \$a" >&2; exit 1; }
        shift 2
        exec $out/libexec/crit-shell -p "$out/share/criticality-shell/apps/\$a" "\$@" ;;
      standins) shift; exec $out/libexec/crit-shell -p $out/share/criticality-shell/hypr/standins "\$@" ;;
    esac
    exec $out/libexec/crit-shell -p $out/share/criticality-shell "\$@"
    EOF
    chmod +x $out/bin/crit-shell
    for entry in reader soundtrim pictures; do
      substituteInPlace $out/share/applications/criticality-$entry.desktop \
        --replace-fail "Exec=crit-shell " "Exec=$out/bin/crit-shell "
    done
    {
      echo '.TH CRIT-SHELL 1 "" "criticality-shell ${finalAttrs.version}" "User Commands"'
      sed -e 's/\\/\\e/g' -e "s/^\\([.']\\)/\\\\\\&\\1/" -e 's/^[A-Z][A-Z '"'"']*$/.fi\n.SH "&"\n.nf/' $out/share/doc/criticality-shell/crit-shell.txt
    } > $out/share/man/man1/crit-shell.1

    # a restart that keeps the old shell's picture up until the new one is
    # drawn (hypr/restart.sh); hyprctl comes from the session
    makeWrapper ${runtimeShell} $out/bin/crit-shell-restart \
      --add-flags $out/share/criticality-shell/hypr/restart.sh \
      --prefix PATH : $out/bin \
      --suffix PATH : ${
        lib.makeBinPath [
          coreutils
          procps
          gawk
          gnugrep
        ]
      }

    # the assistant of a shell on another machine, in a terminal
    # (services/assistant-remote.py); over ssh, this is also its far end.
    # The session's own ssh comes first
    makeWrapper ${python3.withPackages (ps: [ ps.prompt-toolkit ])}/bin/python3 $out/bin/crit-remote \
      --add-flags $out/share/criticality-shell/services/assistant-remote.py \
      --set-default CRITICALITY_COMMAND $out/bin/crit-shell \
      --suffix PATH : ${lib.makeBinPath [ openssh ]}

    # the screen-share portal's picker for recording one window
    # (hypr/share-picker.sh): xdg-desktop-portal-hyprland's
    # screencopy:custom_picker_binary, or the Home Manager module's
    # hyprland.sharePicker.enable; anything else is asked of the running
    # shell (recording.sharePicker), or falls through to
    # hyprland-share-picker, which the portal puts on PATH
    makeWrapper ${runtimeShell} $out/bin/crit-share-picker \
      --add-flags $out/share/criticality-shell/hypr/share-picker.sh \
      --prefix PATH : $out/bin \
      --suffix PATH : ${lib.makeBinPath [ coreutils ]}
  '';

  passthru.shellDir = "share/criticality-shell";

  meta = {
    description = "Reactor-control-room desktop shell for Hyprland, built on Quickshell";
    homepage = "https://github.com/taksyon/criticality-shell";
    changelog = "https://github.com/taksyon/criticality-shell/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.gpl3Only;
    # yours, once you're in maintainers/maintainer-list.nix
    maintainers = [ ];
    platforms = lib.platforms.linux;
    mainProgram = "crit-shell";
  };
})
