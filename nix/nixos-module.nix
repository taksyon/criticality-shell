# nix/nixos-module.nix
self:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.criticality-shell.gpuSampler;
  charge = config.programs.criticality-shell.chargeLimit;
  ddc = config.programs.criticality-shell.ddc;

  # Hand a battery's charge controls to a group: the shell writes them
  # itself, so it needs no root helper. Only the files a driver made.
  chargeAccess = pkgs.writeShellScript "crit-charge-access" ''
    for f in "$1"/conservation_mode "$1"/charge_control_start_threshold \
             "$1"/charge_control_end_threshold "$1"/charge_types; do
      [ -e "$f" ] || continue
      ${pkgs.coreutils}/bin/chgrp ${charge.group} "$f"
      ${pkgs.coreutils}/bin/chmod g+w "$f"
    done
  '';
in
{
  # The NixOS side of the shell: system things a Home Manager module can't
  # do. The performance page's GPU sampler (helper/), which needs
  # CAP_PERFMON to read the xe driver's engine counters and RAPL's energy;
  # the power panel's charge limit, whose sysfs files are root's; and the
  # I2C buses that DDC brightness for external screens goes over.
  options.programs.criticality-shell.gpuSampler = {
    enable = lib.mkEnableOption ''
      the performance page's privileged GPU sampler: per-engine load of an
      Intel (xe) GPU and the chip's power, from counters the kernel keeps
      behind CAP_PERFMON. Installs a wrapper with that one capability'';

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
      defaultText = lib.literalExpression "criticality-shell.packages.\${system}.default";
      description = "The criticality-shell package whose sampler to wrap.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "users";
      description = ''
        Who may run it, besides root. The power reading is coarse (no
        faster than every 500 ms), but it is still a reading of the chip's
        energy, so keep it to the people who use the desktop.
      '';
    };
  };

  options.programs.criticality-shell.chargeLimit = {
    enable = lib.mkEnableOption ''
      the power panel's charge limit: lets a group write the battery's
      charge controls (Lenovo's conservation mode, or the standard
      charge_control_end_threshold), so the shell can hold the battery
      short of full without a root helper'';

    group = lib.mkOption {
      type = lib.types.str;
      default = "users";
      description = "The group that may change the charge limit.";
    };
  };

  options.programs.criticality-shell.ddc = {
    enable = lib.mkEnableOption ''
      DDC/CI brightness for external screens: turns on hardware.i2c, whose
      group (i2c, by default) may then use the monitors' I2C buses. Add
      your user to it'';
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      security.wrappers.crit-gpu-sampler = {
        source = "${cfg.package}/libexec/crit-gpu-sampler";
        owner = "root";
        inherit (cfg) group;
        permissions = "u+rx,g+x";
        capabilities = "cap_perfmon+ep";
      };
    })

    (lib.mkIf charge.enable {
      # Lenovo's ideapad driver puts conservation_mode on its platform
      # device; everyone else's thresholds sit on the battery.
      services.udev.extraRules = ''
        ACTION=="add|bind", SUBSYSTEM=="platform", KERNEL=="VPC2004:*", RUN+="${chargeAccess} /sys%p"
        ACTION=="add", SUBSYSTEM=="power_supply", ATTR{type}=="Battery", RUN+="${chargeAccess} /sys%p"
      '';
    })

    (lib.mkIf ddc.enable {
      hardware.i2c.enable = true;
    })
  ];
}
