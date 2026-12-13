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

    xdg.configFile."criticality/shell.json" = lib.mkIf (cfg.settings != { }) {
      source = json.generate "criticality-shell.json" cfg.settings;
    };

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
