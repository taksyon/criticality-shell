# nix/hm-module.nix
# The Home Manager module, `programs.criticality-shell`: the shell, its
# settings, its Lua helper for Hyprland and the two Hyprland plugins.
self:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.criticality-shell;
  json = pkgs.formats.json { };
in
{
  options.programs.criticality-shell = {
    enable = lib.mkEnableOption "the Criticality status bar";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
      defaultText = lib.literalExpression "criticality-shell.packages.\${system}.default";
      description = "The criticality-shell package to run.";
    };

    settings = lib.mkOption {
      inherit (json) type;
      default = { };
      example = lib.literalExpression ''
        {
          bar.workspaces.shown = 8;
          bar.clock.twentyFourHour = false;
          plant.unitName = "UNIT 02";
        }
      '';
      description = ''
        Written to {file}`$XDG_CONFIG_HOME/criticality/shell.json`. Anything left
        out keeps its default; the shell reloads the file when it changes.
      '';
    };

    hyprland.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Link the shell's Hyprland module to {file}`$XDG_CONFIG_HOME/hypr/criticality.lua`,
        for a Hyprland Lua config to load with
        `require("criticality").setup({ ... })`: the shell's keybinds, its
        layer rules, and starting it with Hyprland (pass `autostart = false`
        there when `systemd.enable` starts it instead).
      '';
    };

    hyprland.plugin = {
      enable = lib.mkEnableOption ''
        the shell's Hyprland plugins: its own, with the SCRAM window close (a
        closing window loses its picture like a cut monitor feed) and more,
        and hyprshapes, for shaped windows.
        Needs `hyprland.enable`; the module's `setup()` loads them (pass
        `plugin = false` there to stop it without a rebuild), and the shell's
        `closeEffect` and `windows` settings drive them
      '';
      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.callPackage ./hyprland-plugin.nix { };
        defaultText = lib.literalExpression "pkgs.callPackage <criticality-shell>/nix/hyprland-plugin.nix { }";
        description = ''
          The plugin, built against the Hyprland the session runs: it refuses
          to load into any other. The default builds it against `pkgs.hyprland`;
          for a Hyprland from elsewhere, `.override { hyprland = ...; }` it.
        '';
      };
      hyprshapes = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        # the flake's input where there is one; imported without the flake
        # (from a submodule, say), the commit hyprshapes.nix pins
        # Built against the Hyprland `package` is, so that a config which
        # overrides that one alone gets a hyprshapes that loads
        default = pkgs.callPackage ./hyprshapes.nix (
          {
            hyprland = cfg.hyprland.plugin.package.hyprland or pkgs.hyprland;
          }
          // lib.optionalAttrs (self ? inputs.hyprshapes) { hyprshapesSource = self.inputs.hyprshapes; }
        );
        defaultText = lib.literalExpression "pkgs.callPackage <criticality-shell>/nix/hyprshapes.nix { }";
        description = ''
          The [hyprshapes](https://github.com/taksyon/hyprshapes) plugin, for
          the shell's shaped windows. The default is built against the same
          Hyprland as `package`. `null` where you load hyprshapes yourself
          (with hyprpm, say: it must not be loaded twice) or want no shapes.
        '';
      };
    };

    hyprland.sharePicker.enable = lib.mkEnableOption ''
      the shell as the screen-share portal's picker for its window recording:
      writes {file}`$XDG_CONFIG_HOME/hypr/xdph.conf` (the whole file) with
      `screencopy:custom_picker_binary` set to the package's
      `crit-share-picker`, so a window picked in the shell's switcher is
      recorded without the portal asking again. Every other share still gets
      Hyprland's own picker, or the shell's with `recording.sharePicker` on
      in its settings. Restart `xdg-desktop-portal-hyprland` after
      switching it on
    '';

    filePortal.enable = lib.mkEnableOption ''
      the shell's file picker for other applications' open and save dialogs,
      as xdg-desktop-portal's file chooser under Hyprland: adds the package to
      `xdg.portal.extraPortals`, names it in `xdg.portal.config.hyprland`,
      and turns `files.portal` on in `settings` (where there are any; a
      {file}`shell.json` of your own needs it set by hand). This is for portals
      that Home Manager sets up (`xdg.portal.enable`); with NixOS's
      (`programs.hyprland` there), use the same option of the NixOS module.
      Restart `xdg-desktop-portal` after switching it on
    '';

    systemd = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Start the bar with the graphical session, as a systemd user service.";
      };
      target = lib.mkOption {
        type = lib.types.str;
        default = config.wayland.systemd.target;
        defaultText = lib.literalExpression "config.wayland.systemd.target";
        description = "The systemd target that starts (and stops) the bar.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];

    xdg.configFile."hypr/criticality.lua" = lib.mkIf cfg.hyprland.enable {
      source = "${cfg.package}/share/criticality-shell/hypr/criticality.lua";
    };

    # where setup() finds the plugins: the store paths themselves, so a
    # rebuild is a new path, and a config reload swaps the old plugin for the
    # new. Two values, not a table: a criticality.lua from before hyprshapes
    # takes the first and leaves the second
    xdg.configFile."hypr/criticality-plugin.lua" =
      lib.mkIf (cfg.hyprland.enable && cfg.hyprland.plugin.enable)
        {
          text = ''
            -- criticality-shell's Hyprland plugin, then hyprshapes, for
            -- criticality.lua's setup().
            -- Generated by Home Manager (programs.criticality-shell.hyprland.plugin).
            return "${cfg.hyprland.plugin.package}/lib/libcriticality-scram.so"${
              lib.optionalString (
                cfg.hyprland.plugin.hyprshapes != null
              ) '', "${cfg.hyprland.plugin.hyprshapes}/lib/libhyprshapes.so"''
            }
          '';
        };

    # xdg-desktop-portal-hyprland reads this as it starts
    xdg.configFile."hypr/xdph.conf" = lib.mkIf cfg.hyprland.sharePicker.enable {
      text = ''
        # Generated by Home Manager (programs.criticality-shell.hyprland.sharePicker).
        screencopy {
            custom_picker_binary = ${cfg.package}/bin/crit-share-picker
        }
      '';
    };

    xdg.configFile."criticality/shell.json" = lib.mkIf (cfg.settings != { }) {
      source = json.generate "criticality-shell.json" (
        lib.recursiveUpdate (lib.optionalAttrs cfg.filePortal.enable { files.portal = true; }) cfg.settings
      );
    };

    # (a file of its own for Hyprland takes the place of the one Hyprland
    # brings, so it says the rest as well)
    xdg.portal = lib.mkIf cfg.filePortal.enable {
      extraPortals = [ cfg.package ];
      config.hyprland = {
        default = lib.mkDefault [
          "hyprland"
          "gtk"
        ];
        "org.freedesktop.impl.portal.FileChooser" = [
          "criticality"
          "gtk"
        ];
      };
    };
    warnings = lib.optional (cfg.filePortal.enable && !config.xdg.portal.enable) ''
      programs.criticality-shell.filePortal.enable does nothing without Home
      Manager's xdg.portal.enable. Where NixOS sets up the portals, use
      programs.criticality-shell.filePortal.enable in its configuration.
    '';

    systemd.user.services.criticality-shell = lib.mkIf cfg.systemd.enable {
      Unit = {
        Description = "Criticality status bar";
        PartOf = [ cfg.systemd.target ];
        After = [ cfg.systemd.target ];
      };
      Service = {
        ExecStart = lib.getExe cfg.package;
        Restart = "on-failure";
        Slice = "app-graphical.slice";
      };
      Install.WantedBy = [ cfg.systemd.target ];
    };
  };
}
