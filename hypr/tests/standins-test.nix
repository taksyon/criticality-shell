# hypr/tests/standins-test.nix
#
# The restart (hypr/restart.sh) and its stand-ins (hypr/standins/), live in
# a Hyprland inside a NixOS test VM (QEMU, in the Nix build sandbox; nothing
# runs on the host). Building this derivation IS running the suite. run.sh
# does it and gathers the results; README.md has what it proves.
#
# flakeRef, host  the flake whose nixosConfigurations.<host>.pkgs has the
#                 Hyprland and the Quickshell to test with. No default.
# committed       false (default): the checkout's tracked files as they
#                 stand in the working tree; true: those of its HEAD commit
# sections        "all" or a comma list
#                 (a section `real...` builds the shell's own package too, and
#                 then the config is one with criticality.lua's setup() in it)
# nonce           any string: a different one runs an unchanged tree again
{
  flakeRef,
  host,
  committed ? false,
  sections ? "all",
  nonce ? "",
}:
let
  flake = builtins.getFlake flakeRef;
  pkgs = flake.nixosConfigurations.${host}.pkgs;
  inherit (pkgs) lib;
  src = builtins.fetchGit ({ url = toString ../..; } // lib.optionalAttrs committed { ref = "HEAD"; });

  real = lib.any (lib.hasPrefix "real") (lib.splitString "," sections);

  # the shell's package as far as the restart goes: the real script and
  # stand-ins, and shell.qml here for the shell
  fake = pkgs.runCommand "criticality-shell-fake" { } ''
    mkdir -p $out/bin $out/share/criticality-shell
    cp -r ${src}/hypr $out/share/criticality-shell/hypr
    cp ${./shell.qml} $out/share/criticality-shell/shell.qml
    cat > $out/bin/crit-shell <<EOF
    #!${pkgs.runtimeShell}
    d=$out/share/criticality-shell
    case \$1 in
      list) exec quickshell list --all ;;
      ipc) exit 0 ;;
      standins) shift; exec quickshell -p \$d/hypr/standins "\$@" >> /tmp/q/standins.out 2>&1 ;;
    esac
    [ ! -e /tmp/q/no-shell ] || exit 0
    [ ! -e /tmp/q/slow ] || sleep "\$(cat /tmp/q/slow)"
    exec quickshell -p \$d "\$@"
    EOF
    cat > $out/bin/crit-shell-restart <<EOF
    #!${pkgs.runtimeShell}
    export PATH=$out/bin:\$PATH
    exec ${pkgs.runtimeShell} $out/share/criticality-shell/hypr/restart.sh "\$@"
    EOF
    chmod +x $out/bin/*
  '';

  shell = if real then pkgs.callPackage "${src}/nix/local.nix" { } else fake;

  # the shell's Hyprland plugin, for the section that loads it
  scram = lib.optionalString (lib.any (s: s == "all" || s == "scram") (lib.splitString "," sections)) "${
    pkgs.callPackage "${src}/nix/hyprland-plugin.nix" { }
  }/lib/libcriticality-scram.so";

  conf = pkgs.writeText "rig.lua" (''
    local f = io.open("/tmp/q/scale")
    local scale = f and f:read("l") or "1.6"
    if f then f:close() end
    hl.monitor({ output = "", mode = "preferred", position = "auto", scale = scale })
    hl.config({
        general = { layout = "dwindle", gaps_in = 5, gaps_out = 20, border_size = 2 },
        dwindle = { preserve_split = true, smart_split = false },
        decoration = { rounding = 12, active_opacity = 0.95, inactive_opacity = 0.95, blur = { enabled = true, size = 6, passes = 2 } },
        cursor = { no_hardware_cursors = true, invisible = true },
        misc = { disable_watchdog_warning = true, disable_hyprland_logo = true, disable_splash_rendering = true, background_color = "rgb(7090b0)" },
        group = { groupbar = { enabled = true, height = 25, gradients = true } },
        input = { follow_mouse = 1 },
        xwayland = { enabled = false },
    })
    hl.curve("std", { type = "bezier", points = { { 0.2, 0 }, { 0, 1 } } })
    for _, l in ipairs({ "windowsIn", "windowsOut", "windowsMove", "fade", "border", "workspaces", "layers" }) do
        hl.animation({ leaf = l, enabled = true, speed = 6, bezier = "std" })
    end
    -- as a config may have it: every floating window in the middle
    hl.window_rule({ match = { float = true }, center = true })
    hl.window_rule({ match = { title = "^(Float.*)$" }, float = true })
  ''
  + lib.optionalString real ''
    -- and the shell's part, as a user has it: its keys, its layers and the
    -- rules for its windows
    package.path = "${src}/hypr/?.lua;" .. package.path
    require("criticality").setup({ autostart = false, plugin = false })
  '');
in
pkgs.testers.runNixOSTest {
  name = "criticality-standins";
  skipTypeCheck = true;
  skipLint = true;
  extraPythonPackages = p: [
    p.pillow
    p.numpy
  ];

  nodes.machine =
    { pkgs, ... }:
    {
      environment.systemPackages = [
        pkgs.foot
        pkgs.grim
        pkgs.quickshell
        pkgs.procps
        pkgs.gawk
        pkgs.socat
        pkgs.wl-clipboard
        shell
        # (the rig's stand-in for the CLI: no model, no network. What it is
        # sent it writes to claude.log beside itself)
        (pkgs.writeShellScriptBin "claude" ''
          [ -e /tmp/q/fake_claude.py ] || cp ${src}/tools/rig/fake_claude.py /tmp/q/
          exec ${pkgs.python3}/bin/python3 -I /tmp/q/fake_claude.py "$@"
        '')
        (pkgs.writeShellScriptBin "watch-it" ''
          exec ${pkgs.python3.withPackages (p: [ p.pillow p.numpy ])}/bin/python3 ${./watch.py} "$@"
        '')
      ];
      environment.variables = {
        XDG_RUNTIME_DIR = "/tmp";
        XDG_CACHE_HOME = "/tmp";
      };
      environment.etc."rig.lua".source = conf;
      environment.etc."lock.qml".source = ./lock.qml;
      programs.hyprland = {
        enable = true;
        package = pkgs.hyprland;
      };
      programs.ydotool.enable = true;
      xdg.portal.enable = lib.mkForce false;
      services.speechd.enable = false;
      services.getty.autologinUser = "alice";
      users.users.alice = {
        isNormalUser = true;
        extraGroups = [ "ydotool" ];
      };
      system.stateVersion = "24.11";
      virtualisation = {
        cores = 4;
        memorySize = 4096;
        qemu.options = [ "-vga none -device virtio-gpu-pci,xres=1920,yres=1200" ];
      };
    };

  testScript = ''
    SECTIONS = "${sections}"
    NONCE = "${nonce}"
    SCRAM = "${scram}"
  ''
  + builtins.readFile ./standins-test.py;
}
