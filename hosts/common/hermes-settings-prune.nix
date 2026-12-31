# Upstream's activation merges the declared Hermes settings into config.yaml and keeps every other key.
# This step runs before that merge and deletes the settings that Nix no longer declares; what Hermes
# wrote itself stays. The last declaration is kept beside config.yaml.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.hermes-agent;
  python = pkgs.python3.withPackages (ps: [ ps.ruamel-yaml ]);
  declared = pkgs.writeText "hermes-declared-settings.json" (builtins.toJSON cfg.settings);
in
{
  config = lib.mkIf (cfg.enable && cfg.configFile == null) {
    home.activation.hermesSettingsPrune =
      lib.hm.dag.entryBetween [ "hermesAgentSetup" ] [ "writeBoundary" ]
        ''
          $DRY_RUN_CMD ${python}/bin/python3 ${./scripts/hermes-settings-prune.py} ${declared} ${
            lib.escapeShellArgs [
              "${cfg.hermesHome}/nix-declared-settings.json"
              "${cfg.hermesHome}/config.yaml"
            ]
          }
        '';
  };
}
