{
  config,
  lib,
  pkgs,
  ...
}:

let
  trampoline = import ../../lib/launchd-trampoline.nix { inherit lib pkgs; };
  prefix = "${trampoline.systemDirectory}/";

  # Every system job whose first program lives in the trampoline directory
  # gets its trampoline installed; the list is read from the rendered jobs.
  firstPrograms = map (job: lib.head (job.serviceConfig.ProgramArguments or [ "" ])) (
    lib.attrValues config.launchd.daemons ++ lib.attrValues config.launchd.user.agents
  );
  jobNames = lib.unique (
    map (lib.removePrefix prefix) (lib.filter (lib.hasPrefix prefix) firstPrograms)
  );

  programArguments = trampoline.programArguments trampoline.systemDirectory;

  # nix-darwin starts every job with a `command` or `script` through /bin/sh, and macOS lists it under that name.
  # Starting it through a trampoline shows the job's own name.
  namedJobs = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule (
        { name, config, ... }:
        {
          config.serviceConfig.ProgramArguments = lib.mkIf (config.command != "") (
            lib.mkForce (
              programArguments name [
                "/bin/sh"
                "-c"
                "exec ${config.command}"
              ]
            )
          );
        }
      )
    );
  };
in
{
  options.launchd = {
    daemons = namedJobs;
    user.agents = namedJobs;
  };

  config._module.args.launchdTrampolineArgs = programArguments;

  config.system.activationScripts.preActivation.text = lib.mkBefore (
    trampoline.install {
      directory = trampoline.systemDirectory;
      names = jobNames;
      owner = {
        user = "root";
        group = "wheel";
      };
    }
  );
}
