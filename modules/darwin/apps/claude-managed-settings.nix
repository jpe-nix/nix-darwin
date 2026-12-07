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

  checkProgram = pkgs.writeShellApplication {
    name = "claude-managed-plugins-check";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
    ];
    text = ''
      managed_settings_file=${lib.escapeShellArg managedSettingsPath}
      expected_settings_file=${lib.escapeShellArg managedSettingsFile}
      workspace_roots=(
        ${lib.concatMapStringsSep "\n" (root: "        ${lib.escapeShellArg root}") cfg.workspaceRoots}
      )

      usage() {
        echo "usage: claude-managed-plugins-check [--settings-file PATH] [--workspace-root PATH ...]" >&2
        exit 2
      }

      while (( $# > 0 )); do
        case "$1" in
          --settings-file)
            (( $# >= 2 )) || usage
            managed_settings_file=$2
            shift 2
            ;;
          --workspace-root)
            (( $# >= 2 )) || usage
            workspace_roots+=("$2")
            shift 2
            ;;
          *)
            usage
            ;;
        esac
      done

      settings_list=$(mktemp)
      trap 'rm -f "$settings_list"' EXIT

      if ${if cfg.managedSettings == { } then "false" else "true"}; then
        if [[ ! -f "$managed_settings_file" ]]; then
          echo "claude-managed-plugins-check: managed settings file is missing: $managed_settings_file" >&2
          exit 1
        fi

        if ! ${pkgs.diffutils}/bin/cmp -s "$expected_settings_file" "$managed_settings_file"; then
          echo "claude-managed-plugins-check: managed settings file differs from the rendered configuration: $managed_settings_file" >&2
          exit 1
        fi
      fi

      for root in "''${workspace_roots[@]}"; do
        if [[ ! -d "$root" ]]; then
          echo "claude-managed-plugins-check: workspace root is missing: $root" >&2
          exit 1
        fi

        if ! ${pkgs.findutils}/bin/find "$root" -maxdepth 6 \
          \( -type d \( -name .git -o -name node_modules \) -prune \) -o \
          \( \( -type f -o -type l \) \
            \( -path '*/.claude/settings.json' -o -path '*/.claude/settings.local.json' \) -print0 \) \
          > "$settings_list"; then
          echo "claude-managed-plugins-check: failed to search workspace root: $root" >&2
          exit 1
        fi

        while IFS= read -r -d $'\0' settings_path; do
          if ! ${pkgs.jq}/bin/jq empty "$settings_path" >/dev/null 2>&1; then
            echo "claude-managed-plugins-check: invalid JSON in project settings: $settings_path" >&2
            exit 1
          fi

          while IFS= read -r plugin_id; do
            if ${pkgs.jq}/bin/jq -e --arg plugin "$plugin_id" \
              '(.enabledPlugins // {}) | if type == "object" then .[$plugin] == false else false end' \
              "$settings_path" >/dev/null; then
              echo "claude-managed-plugins-check: $settings_path disables managed plugin $plugin_id" >&2
              exit 1
            fi
          done < <(
            ${pkgs.jq}/bin/jq -r \
              '(.enabledPlugins // {}) | if type == "object" then to_entries[] | select(.value == true) | .key else empty end' \
              "$expected_settings_file"
          )
        done < "$settings_list"
      done

      if ${if cfg.managedSettings == { } then "true" else "false"}; then
        echo "claude-managed-plugins-check: no managed settings configured; no managed plugin disables found"
      elif (( ''${#workspace_roots[@]} == 0 )); then
        echo "claude-managed-plugins-check: managed settings match; no workspace roots configured"
      else
        echo "claude-managed-plugins-check: managed settings match and no project settings disable a managed plugin"
      fi
    '';
  };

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

    workspaceRoots = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Workspace directories searched for project Claude Code settings.";
    };
  };

  config = {
    environment.systemPackages = [ checkProgram ];
    system.activationScripts.postActivation.text = lib.mkAfter activationText;
  };
}
