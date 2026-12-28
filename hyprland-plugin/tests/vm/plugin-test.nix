# hyprland-plugin/tests/vm/plugin-test.nix
#
# The shell's two Hyprland plugins, criticality-scram and hyprshapes, live
# in a Hyprland inside a NixOS test VM (QEMU, in the Nix build sandbox;
# nothing runs on the host).
# Building this derivation IS running the suite. run.sh does it and gathers
# the results; README.md has what it proves. By hand:
#   nix build --impure --no-link --print-out-paths --max-jobs 2 -L \
#     --expr 'import ./plugin-test.nix { flakeRef = "..."; host = "..."; }'
#
# flakeRef, host  the Hyprland to test against: the flake whose
#                 nixosConfigurations.<host>.pkgs carries the Hyprland in
#                 use (a plugin only loads into the Hyprland it was built
#                 for), and everything else of the VM. No default.
# committed       false (default): the plugin, criticality.lua and the test
#                 scripts are this checkout's tracked files as they stand
#                 in the working tree, uncommitted changes to them
#                 included (builtins.fetchGit of the checkout: untracked
#                 and ignored files, a build directory say, never get in).
#                 true: the files of the checkout's HEAD commit.
# strict          true: the build fails when a check does (nothing lands in
#                 the store then; the log has every CHECK line). false
#                 (default): the build succeeds whatever the checks say and
#                 results.json in $out has them all.
# sections        which sections run: "all" or a comma list (selftest, load,
#                 shapes, scram, swap).
# swapFrom        the commit whose plugin and criticality.lua section swap
#                 starts from: the last one with the shapes in the shell's
#                 own plugin. "": none, and no section swap.
# nonce           any string: a different one makes Nix run the suite again
#                 on an unchanged tree.
{
  flakeRef,
  host,
  committed ? false,
  strict ? false,
  sections ? "all",
  swapFrom ? "4776ced632240e030d646bf6f2096b3c1e99ca99",
  nonce ? "",
}:
let
  flake = builtins.getFlake flakeRef;
  pkgs = flake.nixosConfigurations.${host}.pkgs;
  inherit (pkgs) lib;

  # the checkout these files are in, as a clean copy in the store
  src = builtins.fetchGit (
    { url = toString ../../..; } // lib.optionalAttrs committed { ref = "HEAD"; }
  );
  here = "${src}/hyprland-plugin/tests/vm";

  hyprland = pkgs.hyprland;
  plugin = pkgs.callPackage "${src}/nix/hyprland-plugin.nix" { };
  pluginSo = "${plugin}/lib/libcriticality-scram.so";
  hyprshapes = pkgs.callPackage "${src}/nix/hyprshapes.nix" { };
  shapesSo = "${hyprshapes}/lib/libhyprshapes.so";

  # the shell's own Lua helper, as ~/.config/hypr/criticality.lua is linked
  critLua = "${src}/hypr/criticality.lua";

  # the plugin and the helper from before hyprshapes (section swap)
  oldSrc = builtins.fetchGit {
    url = toString ../../..;
    rev = swapFrom;
  };
  oldPlugin = pkgs.callPackage "${oldSrc}/nix/hyprland-plugin.nix" { };

  # what the shell sends over `hyprctl eval` for its shaped windows, out of
  # its own services/Hypr.qml (shell_lua.py)
  shellLua =
    pkgs.runCommand "shell-lua.json"
      {
        nativeBuildInputs = [
          pkgs.python3
          pkgs.quickjs
        ];
      }
      ''
        python3 ${here}/shell_lua.py ${src}/services/Hypr.qml > shell.js
        qjs --std shell.js > $out
      '';

  # As a user's config: package.path to the config dir, criticality.lua's
  # setup() loads the plugins the note names (so the config is read once
  # before and again after they are in), then shaped_rule for foot. The note
  # is the Home Manager module's file, written by the test script (helpers.py
  # note()). Every read of the config leaves a line in /tmp/q/reads.
  rigBase = ''
    package.path = "@CONF@/?.lua;/etc/hypr-crit/?.lua;" .. package.path
    do
        local f = io.open("/tmp/q/reads", "a")
        if f then f:write("read\n") f:close() end
    end
    hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "1.6" })
    hl.config({
        animations = { enabled = false },
        xwayland = { enabled = false },
        cursor = { no_hardware_cursors = true, invisible = true },
        misc = { disable_hyprland_logo = true, disable_splash_rendering = true, background_color = "rgb(808080)" },
        general = {
            border_size = 3,
            gaps_in = 0,
            gaps_out = 0,
            col = { active_border = "rgb(00ff00)", inactive_border = "rgb(ff0000)" },
        },
        decoration = { rounding = 0, shadow = { enabled = false }, blur = { enabled = false } },
        input = { follow_mouse = 1, accel_profile = "flat", sensitivity = 0 },
        debug = { disable_logs = false },
    })
    hl.curve("linear", { type = "bezier", points = { {0, 0}, {1, 1} } })
    hl.animation({ leaf = "border", enabled = true, speed = 10, bezier = "linear" })
    hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true })
  '';
  rigPlugin = ''

    local crit = require("criticality")
    crit.pluginNote = "/tmp/q/plugin-note.lua"
    crit.setup({ autostart = false })

    hl.window_rule({ match = { class = "^(foot|wev)$" }, float = true })
    crit.shaped_rule({ class = "^(foot)$" }, "rect cut:14")
    hl.window_rule({ match = { class = "^(scram.*)$" }, float = true })
  '';
  rig = conf: builtins.replaceStrings [ "@CONF@" ] [ conf ] (rigBase + rigPlugin);
  rigConfig = pkgs.writeText "rig.lua" (rig "/etc/hypr-crit");
  # the same with a criticality.lua that can be changed under it (section
  # swap): /tmp/q/conf's
  swapConfig = pkgs.writeText "rig-swap.lua" (rig "/tmp/q/conf");

  # the Lua side of the test: results written to files (eval prints only ok/error)
  shapeTestLua = pkgs.writeText "shapetest.lua" ''
    local T = {}
    local function w(path, s)
        local f = assert(io.open(path, "w"))
        f:write(s)
        f:close()
    end
    T.w = w
    function T.status(path)
        if not (hl.plugin and hl.plugin.hyprshapes) then return w(path, "NO API\n") end
        w(path, hl.plugin.hyprshapes.status())
    end
    function T.get(sel, path)
        if not (hl.plugin and hl.plugin.hyprshapes) then return w(path, "spec=NOAPI\n") end
        local spec, o, why = hl.plugin.hyprshapes.get(sel)
        local lines = { "spec=" .. tostring(spec), "why=" .. tostring(why) }
        if o then
            for _, c in ipairs(o) do
                local t = {}
                for i, v in ipairs(c) do t[i] = string.format("%.4f", v) end
                lines[#lines + 1] = "c=" .. table.concat(t, ",")
            end
        end
        w(path, table.concat(lines, "\n") .. "\n")
    end
    function T.set(sel, spec, path)
        local ok, err = hl.plugin.hyprshapes.set(sel, spec)
        w(path, tostring(ok) .. "\n" .. tostring(err) .. "\n")
    end
    function T.clear(sel, path)
        w(path, tostring(hl.plugin.hyprshapes.clear(sel)) .. "\n")
    end
    function T.notes(path)
        local out = {}
        for _, n in ipairs(hl.notification.get() or {}) do
            local ok, t = pcall(function() return n:get_text() end)
            out[#out + 1] = ok and tostring(t) or tostring(n)
        end
        w(path, table.concat(out, "\n") .. "\n")
    end
    return T
  '';

  # A darkroom stand-in: a see-through Quickshell window titled Exposure whose
  # input region (mask) is a cross, as modules/shutter/Preview.qml gives its plates.
  darkroomQml = pkgs.writeText "shell.qml" ''
    import QtQuick
    import Quickshell
    ShellRoot {
        FloatingWindow {
            title: "Exposure"
            color: "transparent"
            implicitWidth: 400
            implicitHeight: 300
            Rectangle { id: vbar; x: 140; y: 0; width: 120; height: 300; color: "#c08000" }
            Rectangle { id: hbar; x: 0; y: 100; width: 400; height: 100; color: "#c08000" }
            mask: Region {
                Region { item: vbar }
                Region { item: hbar }
            }
        }
    }
  '';

  # A plate window's stand-in: see-through, its content a plate inset as
  # the shell's Panel is, of the class every window of the shell has. The
  # shape and the tag come from what the shell sends (shellLua).
  plateQml = pkgs.writeText "shell.qml" ''
    import QtQuick
    import Quickshell
    ShellRoot {
        FloatingWindow {
            title: "Plate"
            color: "transparent"
            implicitWidth: 400
            implicitHeight: 300
            Rectangle { x: 40; y: 40; width: 320; height: 220; color: "#c08000" }
        }
    }
  '';

  # A plate with clear room at either side, as the settings window's tablet
  # has for its panels: the window's visible region is the plate alone, so
  # that no blur is drawn behind the room (components/AppWindow.qml).
  roomQml = pkgs.writeText "shell.qml" ''
    import QtQuick
    import Quickshell
    import Quickshell.Hyprland
    ShellRoot {
        FloatingWindow {
            title: "Room"
            color: "transparent"
            implicitWidth: 500
            implicitHeight: 300
            Rectangle { id: tablet; x: 150; width: 200; height: 300; color: "#c08000" }
            HyprlandWindow.visibleMask: Region { item: tablet }
        }
    }
  '';
  # and what is seen through the room: nothing blurs without showing on it
  stripesQml = pkgs.writeText "shell.qml" ''
    import QtQuick
    import Quickshell
    ShellRoot {
        FloatingWindow {
            title: "Stripes"
            color: "black"
            implicitWidth: 800
            implicitHeight: 500
            Repeater {
                model: 50
                Rectangle { required property int index; x: index * 20; width: 10; height: 1000; color: "white" }
            }
        }
    }
  '';

  # the test script's parts: the helpers, then a file a section, then the
  # order they run in and the end
  scriptParts = [
    "helpers.py"
    "scram.py"
    "both.py"
    "swap.py"
    "main.py"
  ];

  # pix.py and pix_selftest.py, importable by the test script
  pixDir = pkgs.runCommand "plugin-pix" { } ''
    mkdir -p $out
    cp ${here}/pix.py ${here}/pix_selftest.py $out/
  '';

  hev = pkgs.writeShellScriptBin "hev" ''
    # hev FILE: run a Lua file inside Hyprland (hyprctl eval prints ok or the error)
    exec hyprctl eval "dofile('$1')"
  '';
in
pkgs.testers.runNixOSTest {
  name = "criticality-plugins";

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
        pkgs.wev
        pkgs.grim
        pkgs.jq
        pkgs.socat
        pkgs.quickshell
        pkgs.procps
        pkgs.gdb
        hev
      ];

      environment.variables = {
        AQ_TRACE = "1";
        HYPRLAND_TRACE = "1";
        XDG_RUNTIME_DIR = "/tmp";
        XDG_CACHE_HOME = "/tmp";
        QT_QUICK_BACKEND = "software";
      };

      environment.etc."rig.lua".source = rigConfig;
      environment.etc."rig-swap.lua".source = swapConfig;
      environment.etc."hypr-crit/criticality.lua".source = critLua;
      environment.etc."hypr-crit/shapetest.lua".source = shapeTestLua;
      environment.etc."darkroom/shell.qml".source = darkroomQml;
      environment.etc."plate/shell.qml".source = plateQml;
      environment.etc."room/shell.qml".source = roomQml;
      environment.etc."stripes/shell.qml".source = stripesQml;
      environment.etc."crit-old/criticality.lua" = lib.mkIf (swapFrom != "") {
        source = "${oldSrc}/hypr/criticality.lua";
      };
      fonts.packages = [ pkgs.nerd-fonts.hack ];
      programs.hyprland = {
        enable = true;
        package = hyprland;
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

      # Room for the core of a Hyprland that a case brings down:
      # systemd-coredump writes it whole before it reads the stack out of
      # it, and on the default 1 GB disk that failed.
      systemd.coredump.settings.Coredump = {
        ProcessSizeMax = "6G";
        ExternalSizeMax = "6G";
        MaxUse = "6G";
        KeepFree = "512M";
      };

      virtualisation = {
        cores = 2;
        memorySize = 4096;
        diskSize = 8192;
        qemu.options = [ "-vga none -device virtio-gpu-pci,xres=1920,yres=1200" ];
      };
    };

  # One Python script out of the parts, in this order (a section's own
  # file goes before main.py). PART notes where each begins, so that a
  # traceback's line can be given as the file's.
  testScript = ''
    STRICT = ${if strict then "True" else "False"}
    SECTIONS = "${sections}"
    PLUGIN = "${pluginSo}"
    SHAPES = "${shapesSo}"
    OLD = "${lib.optionalString (swapFrom != "") "${oldPlugin}/lib/libcriticality-scram.so"}"
    SHELL_LUA = "${shellLua}"
    SOURCE = "${
      if committed then "commit ${src.rev}" else "working tree at ${src.dirtyRev or src.rev}"
    }"
    NONCE = "${nonce}"
    import sys
    sys.path.insert(0, "${pixDir}")
    PARTS = []
    def PART(name):
        PARTS.append((sys._getframe(1).f_lineno, name))
  ''
  + lib.concatMapStrings (
    f: "PART(${builtins.toJSON f})\n" + builtins.readFile "${here}/${f}"
  ) scriptParts;
}
