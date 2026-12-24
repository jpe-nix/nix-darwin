{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.claude-code;
  managedSettingsJson = builtins.toJSON cfg.managedSettings;
  managedSettingsFile = pkgs.writeText "claude-code-managed-settings.json" managedSettingsJson;
  managedSettingsHash = builtins.hashString "sha256" managedSettingsJson;
  managedSettingsPath = "/Library/Application Support/ClaudeCode/managed-settings.json";
  managedSettingsDirectory = "/Library/Application Support/ClaudeCode";
  ownershipMarker = "${managedSettingsDirectory}/.managed-settings.json.nix-darwin-owner";

  activationText =
    if cfg.managedSettings != { } then
      ''
        install -d -o root -g wheel -m 0755 "${managedSettingsDirectory}"
        marker_tmp="${ownershipMarker}.tmp"
        printf '%s\n' '${managedSettingsHash}' > "$marker_tmp"
        chown root:wheel "$marker_tmp"
        chmod 0644 "$marker_tmp"
        mv -f "$marker_tmp" "${ownershipMarker}"
        install -o root -g wheel -m 0644 "${managedSettingsFile}" "${managedSettingsPath}"
      ''
    else
      ''
        if [ -f "${ownershipMarker}" ]; then
          IFS= read -r expected_hash < "${ownershipMarker}" || expected_hash=""
          if [ -f "${managedSettingsPath}" ]; then
            actual_hash="$(/usr/bin/shasum -a 256 "${managedSettingsPath}" | /usr/bin/cut -d ' ' -f 1)"
            if [ "$actual_hash" = "$expected_hash" ]; then
              rm -f "${managedSettingsPath}"
            fi
          fi
          rm -f "${ownershipMarker}"
          rmdir "${managedSettingsDirectory}" 2>/dev/null || true
        fi
      '';
in
{
  options.programs.claude-code = {
    managedSettings = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = "Claude Code system-wide managed settings, rendered as JSON.";
    };
  };

  config.system.activationScripts.postActivation.text = lib.mkAfter activationText;
}
