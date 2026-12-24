# Evaluate the default host's activation script: it installs the managed
# settings file with root as its owner.
{
  pkgs,
  configs,
}:
let
  inherit (pkgs) lib;
  managedSettings = {
    enabledPlugins = {
      "jpe-ai-delegation@jacobpevans-cc-plugins" = true;
    };
  };
  defaultConfig = configs.default.config;
  activation = defaultConfig.system.activationScripts.postActivation.text;
  settingsJson = builtins.toJSON managedSettings;
  settingsFile = pkgs.writeText "claude-code-managed-settings.json" settingsJson;
in
assert defaultConfig.programs.claude-code.managedSettings == managedSettings;
assert lib.hasInfix (builtins.unsafeDiscardStringContext settingsFile) activation;
assert lib.hasInfix "install -d -o root -g wheel -m 0755" activation;
assert lib.hasInfix "install -o root -g wheel -m 0644" activation;
assert lib.hasInfix "/Library/Application Support/ClaudeCode/managed-settings.json" activation;
assert builtins.readFile settingsFile == settingsJson;
pkgs.runCommand "check-claude-managed-settings" { } "touch $out"
