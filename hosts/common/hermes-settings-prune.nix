# Upstream's activation merges the declared Hermes settings into config.yaml and keeps every other key.
# This step runs before that merge and deletes the settings that Nix no longer declares; what Hermes
# wrote itself stays. The declaration is recorded beside config.yaml after the merge, so an interrupted
# activation never records settings that did not reach the file.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.hermes-agent;
  python = pkgs.python3.withPackages (ps: [ ps.ruamel-yaml ]);
  last = lib.escapeShellArg "${cfg.hermesHome}/nix-declared-settings.json";
  declared = pkgs.writeText "hermes-declared-settings.json" (builtins.toJSON cfg.settings);
in
{
  config = lib.mkIf (cfg.enable && cfg.configFile == null) {
    home.activation = {
      hermesSettingsPrune = lib.hm.dag.entryBetween [ "hermesAgentSetup" ] [ "writeBoundary" ] ''
        $DRY_RUN_CMD ${python}/bin/python3 ${./scripts/hermes-settings-prune.py} ${declared} ${last} ${lib.escapeShellArg "${cfg.hermesHome}/config.yaml"}
      '';
      hermesSettingsRecord = lib.hm.dag.entryAfter [ "hermesAgentSetup" ] ''
        $DRY_RUN_CMD install -m 0600 ${declared} ${last}
      '';
    };
  };
}
