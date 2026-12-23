# mac-studio nix-prebuild

{
  lib,
  hostConfig,
  launchdTrampolineArgs,
  ...
}:

let
  userConfig = import ../../lib/user-config.nix;
in
{
  # nix-prebuild: warm the published v4 darwin closure on a schedule so the next
  # release-based `darwin-rebuild switch` is a near-instant cache hit.
  #
  # The `?ref=v4` literal below is DELIBERATE: this agent follows the latest
  # published v4 release. Keep it on the floating major tag, not a branch or a
  # fixed release.
  # Plain launchd agent (no claude, no token) — inline ProgramArguments, logs to
  # ~/Library/Logs/nix-prebuild/, Background priority.
  #
  # The nix binary is the daemon's own (Determinate installs it under the
  # default profile; nothing links it into /run/current-system/sw/bin). A
  # program path that does not exist makes launchd fail the spawn with
  # EX_CONFIG and the agent never runs.
  #
  # launchd starts the named trampoline, which starts nix, because launchd
  # refuses this binary as a job's first program.
  launchd.user.agents.nix-prebuild.serviceConfig = {
    Label = "com.nix-darwin.nix-prebuild";
    ProgramArguments = launchdTrampolineArgs "nix-prebuild" [
      "/nix/var/nix/profiles/default/bin/nix"
      "build"
      "github:jpe-nix/nix-darwin?ref=v4#darwinConfigurations.${hostConfig.hostName}.system"
      "--no-link"
      "--print-build-logs"
    ];
    StartCalendarInterval = [
      {
        Hour = 4;
        Minute = 37;
      }
    ];
    ProcessType = "Background";
    StandardOutPath = "${userConfig.user.homeDir}/Library/Logs/nix-prebuild/nix-prebuild.log";
    # nix writes build progress to stderr; one file keeps the log readable.
    StandardErrorPath = "${userConfig.user.homeDir}/Library/Logs/nix-prebuild/nix-prebuild.log";
    EnvironmentVariables = {
      HOME = userConfig.user.homeDir;
      PATH = "/nix/var/nix/profiles/default/bin:/run/current-system/sw/bin:/usr/bin:/bin";
    };
  };

  # nix-prebuild writes to its own log dir; create it with user ownership.
  system.activationScripts.postActivation.text = lib.mkAfter ''
    /usr/bin/install -d -o ${userConfig.user.name} -g staff "${userConfig.user.homeDir}/Library/Logs/nix-prebuild"
  '';
}
