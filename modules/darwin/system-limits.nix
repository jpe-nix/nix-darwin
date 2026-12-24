# System Resource Limits
#
# Raises file-descriptor and process limits for workloads that memory-map many
# multi-GB model shards and spawn large thread pools. The kern.* sysctls are
# VOLATILE (reset on reboot), so they re-apply via a RunAtLoad launchd daemon
# AND at activation; `launchctl limit maxfiles` is set in the same pass.
#
# There is no first-class nix-darwin option for these — native sysctl/launchctl
# surfaces only.

{
  lib,
  config,
  pkgs,
  launchdTrampolineArgs,
  ...
}:

let
  cfg = config.system.resourceLimits;
  agentNofile = import ../../lib/agent-nofile.nix;
  optStr = v: if v == null then "" else toString v;

  applyScript = pkgs.writeShellApplication {
    name = "system-limits-apply";
    runtimeInputs = [ ];
    text = builtins.readFile ./scripts/system-limits.sh;
  };

  # Reused by the root daemon and activation.
  limitsEnv = {
    # Open files, system-wide and per process: high enough for large mmap'd model
    # shards. At or above INT_MAX (2147483647) macOS reads a negative number and
    # panics.
    MAXFILES = "524288";
    MAXFILESPERPROC = "524288";
    # Dispatch worker threads one process may have scheduled, blocked ones
    # included. macOS sets 5 per core. A service whose threads all wait for a reply
    # cannot start one to handle that reply, so many simultaneous program launches
    # need headroom. 512 is the total per process (kern.wq_max_threads).
    MAXCONSTRAINEDTHREADS = "400";
    LAUNCHCTL_MAXFILES_SOFT = optStr cfg.launchctlMaxFiles.soft;
    LAUNCHCTL_MAXFILES_HARD = optStr cfg.launchctlMaxFiles.hard;
  };
in
{
  options.system.resourceLimits = {
    enable = lib.mkEnableOption "Raised file-descriptor / process limits for large-model workloads";

    launchctlMaxFiles = {
      soft = lib.mkOption {
        type = lib.types.nullOr lib.types.ints.positive;
        default = agentNofile;
        description = ''
          Soft limit for `launchctl limit maxfiles`. Set both soft and hard, or
          set both null to skip the launchctl limit.
        '';
      };
      hard = lib.mkOption {
        type = lib.types.nullOr lib.types.ints.positive;
        default = agentNofile;
        description = ''
          Hard limit for `launchctl limit maxfiles`. Set both soft and hard, or
          set both null to skip the launchctl limit.
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = (cfg.launchctlMaxFiles.soft == null) == (cfg.launchctlMaxFiles.hard == null);
        message = "system.resourceLimits.launchctlMaxFiles soft and hard must both be set or both null.";
      }
    ];

    # Boot-time: re-apply the volatile kern.* sysctls + launchctl limit.
    launchd.daemons.set-resource-limits = {
      serviceConfig = {
        Label = "dev.local.set-resource-limits";
        # At boot launchd loads this job before /nix is mounted; the trampoline waits for it.
        ProgramArguments = launchdTrampolineArgs "set-resource-limits" [ (lib.getExe applyScript) ];
        EnvironmentVariables = limitsEnv;
        RunAtLoad = true;
        KeepAlive = false;
        StandardOutPath = "/var/log/set-resource-limits.log";
        StandardErrorPath = "/var/log/set-resource-limits.log";
      };
    };

    # darwin-rebuild switch: apply immediately (do not wait for next boot).
    system.activationScripts.postActivation.text = lib.mkAfter ''
      ${lib.concatStringsSep " " (lib.mapAttrsToList (n: v: "${n}=${lib.escapeShellArg v}") limitsEnv)} \
        ${lib.getExe applyScript}
    '';
  };
}
