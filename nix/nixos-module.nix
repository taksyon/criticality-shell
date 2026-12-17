self:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.criticality-shell.gpuSampler;
in
{
  # The NixOS side of the shell: system things a Home Manager module can't
  # do. For now, the performance page's GPU sampler (helper/), which needs
  # CAP_PERFMON to read the xe driver's engine counters and RAPL's energy.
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

  config = lib.mkIf cfg.enable {
    security.wrappers.crit-gpu-sampler = {
      source = "${cfg.package}/libexec/crit-gpu-sampler";
      owner = "root";
      inherit (cfg) group;
      permissions = "u+rx,g+x";
      capabilities = "cap_perfmon+ep";
    };
  };
}
