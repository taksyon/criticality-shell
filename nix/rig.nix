# nix/rig.nix
# The programs the test rig (tools/rig) drives the shell with, as one
# environment: `pkgs.callPackage ./nix/rig.nix { }`, then its bin/ on PATH.
# tools/rig/run builds it by itself when one of them is missing.
{
  buildEnv,
  sway,
  grim,
  wtype,
  dbus,
  python3,
  qt6,
  util-linux,
  wl-clipboard,
  poppler-utils,
  lua5_5,
}:
buildEnv {
  name = "criticality-rig-tools";
  paths = [
    # the headless compositor the shell is shown on (and swaymsg)
    sway
    # screenshots, and typing
    grim
    wtype
    # dbus-daemon: the private session bus; dbus-send: notifications
    dbus
    python3
    # unshare: the shell runs in a network namespace with no interface
    util-linux
    # wl-copy: a check puts text on the rig's clipboard
    wl-clipboard
    # the PDF reader's checks (the package's own PATH has it too)
    poppler-utils
    # hypr/criticality.lua is run against a stand-in for Hyprland
    lua5_5
    # qmllint, for the static checks (and qmlformat)
    qt6.qtdeclarative
  ];
  pathsToLink = [ "/bin" ];
}
