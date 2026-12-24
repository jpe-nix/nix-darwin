# Evaluate the default host's activation script and run the managed plugin
# command against clean and disabling project-settings fixtures.
{
  pkgs,
  configs,
  src,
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
  checkProgram = lib.findFirst (
    package: (package.name or "") == "claude-managed-plugins-check"
  ) null defaultConfig.environment.systemPackages;
in
assert defaultConfig.programs.claude-code.managedSettings == managedSettings;
assert lib.hasInfix (builtins.unsafeDiscardStringContext settingsFile) activation;
assert lib.hasInfix "install -d -o root -g wheel -m 0755" activation;
assert lib.hasInfix "install -o root -g wheel -m 0644" activation;
assert lib.hasInfix "/Library/Application Support/ClaudeCode/managed-settings.json" activation;
assert builtins.readFile settingsFile == settingsJson;
assert checkProgram != null || throw "claude-managed-plugins-check is missing from systemPackages";
pkgs.runCommand "check-claude-managed-settings"
  {
    nativeBuildInputs = [
      pkgs.bats
      pkgs.bash
    ];
    CLAUDE_MANAGED_PLUGINS_CHECK = "${checkProgram}/bin/claude-managed-plugins-check";
    CLAUDE_MANAGED_SETTINGS_EXPECTED = settingsFile;
  }
  ''
    cd ${src}
    bats --print-output-on-failure tests/shell/darwin/test_claude_managed_plugins_check.bats
    touch "$out"
  ''
