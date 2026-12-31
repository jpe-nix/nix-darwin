{
  pkgs,
  darwin,
  src,
}:
let
  nofile = import ../agent-nofile.nix;
  render =
    enabled:
    (darwin.lib.darwinSystem {
      system = "aarch64-darwin";
      modules = [
        (src + "/modules/darwin/launchd-trampolines.nix")
        (src + "/modules/darwin/system-limits.nix")
        {
          nix.enable = false;
          system.stateVersion = 6;
          system.resourceLimits.enable = enabled;
        }
      ];
    }).config;
  enabled = render true;
  disabled = render false;
  daemon = enabled.launchd.daemons.set-resource-limits.serviceConfig;
  env = daemon.EnvironmentVariables;
  bootJob = enabled.launchd.daemons.activate-system.serviceConfig.ProgramArguments;
  activation = enabled.system.activationScripts.script.text;
in
assert nofile > 0;
assert env.LAUNCHCTL_MAXFILES_SOFT == toString nofile;
assert env.LAUNCHCTL_MAXFILES_HARD == toString nofile;
assert pkgs.lib.hasInfix "LAUNCHCTL_MAXFILES_SOFT=${pkgs.lib.escapeShellArg (toString nofile)}"
  activation;
assert pkgs.lib.hasInfix "LAUNCHCTL_MAXFILES_HARD=${pkgs.lib.escapeShellArg (toString nofile)}"
  activation;
assert !(pkgs.lib.hasPrefix "/nix/" (builtins.head daemon.ProgramArguments));
assert baseNameOf (builtins.head bootJob) == "activate-system";
assert pkgs.lib.hasInfix "launchd-trampolines/activate-system" activation;
assert env.MAXCONSTRAINEDTHREADS == "400";
assert pkgs.lib.hasInfix "MAXCONSTRAINEDTHREADS=400" activation;
assert !(pkgs.lib.hasInfix "system-limits-apply" disabled.system.activationScripts.script.text);
pkgs.runCommand "check-agent-nofile" { } ''
  touch "$out"
''
