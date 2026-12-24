# Cribl Edge Service Management
#
# Manages Cribl Edge as a Nix-built package with a declarative launchd daemon.
# No .pkg installer, no Cribl Cloud install-edge.sh — the binary comes from
# packages/cribl-edge.nix and is immutable in the Nix store. Mutable state
# (config, queues, logs) lives under cfg.dataDir (default /opt/cribl-data).
#
# This module owns the configuration: the declarative files render into
# <dataDir>/local/edge/ on every activation (docs/CRIBL-GITOPS.md).
#
# Service runs as root (temporary — revert serviceUser/serviceGroup to cribl:cribl when ready).

{
  lib,
  config,
  pkgs,
  launchdTrampolineArgs,
  homelab-contracts,
  ...
}:

let
  cfg = config.programs.cribl-edge;

  # userConfig is not a specialArg for darwin modules (only threaded to
  # home-manager), so import it directly like hosts/common/cribl.nix does —
  # used below to resolve the codex/gemini pack file-input home paths.
  userConfig = import ../../../lib/user-config.nix;

  # Change-detection hash over everything that must reach the running daemon:
  # declarative config files AND deployed packs. Used to gate the postActivation
  # restart below and (for continuity) the plist env marker. The plist sha alone
  # hashed only configFiles, so a pack-only change would go undetected.
  declaredConfigSha = builtins.hashString "sha256" (
    builtins.toJSON {
      files = cfg.standalone.configFiles;
      packs = lib.mapAttrs (_: toString) cfg.packs;
    }
  );

  deployPackScript = pkgs.writeShellApplication {
    name = "cribl-deploy-pack";
    runtimeInputs = [ pkgs.jq ];
    text = builtins.readFile ./scripts/cribl-edge-deploy-pack.sh;
  };

  prunePacksScript = pkgs.writeShellApplication {
    name = "cribl-prune-packs";
    runtimeInputs = [ pkgs.jq ];
    text = builtins.readFile ./scripts/cribl-edge-prune-packs.sh;
  };

  # Render each declarative standalone config file into the Nix store; the
  # activation script installs them under <dataDir>/local/edge/.
  #
  # The `edge` tree is load-bearing: Cribl Edge merges default/edge/ with
  # local/edge/ for its I/O configuration (inputs, outputs, pipelines). This
  # module originally installed into local/cribl/ — Stream's tree — and Edge
  # silently ignored it: the node ran only the default/edge/inputs.yml
  # sources and never shipped a single declared event. On an Edge node,
  # local/cribl/ holds only runtime system files (auth, cribl.inited). The
  # install below also removes any copy of each declared file from that
  # legacy location so stale I/O config can't masquerade as live.
  standaloneConfigInstall = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (relPath: text: ''
      /usr/bin/install -d -o ${cfg.serviceUser} -g ${cfg.serviceGroup} \
        "$(/usr/bin/dirname "${cfg.dataDir}/local/edge/${relPath}")"
      /usr/bin/install -m 0644 -o ${cfg.serviceUser} -g ${cfg.serviceGroup} \
        ${pkgs.writeText (builtins.replaceStrings [ "/" ] [ "-" ] relPath) text} \
        "${cfg.dataDir}/local/edge/${relPath}"
      /bin/rm -f "${cfg.dataDir}/local/cribl/${relPath}"
    '') cfg.standalone.configFiles
  );
in
{
  options.programs.cribl-edge = {
    enable = lib.mkEnableOption "Cribl Edge service management";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../../../packages/cribl-edge.nix { inherit homelab-contracts; };
      description = "The Cribl Edge package to use.";
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/opt/cribl-data";
      description = "Writable volume directory for Cribl state and configuration.";
    };

    serviceUser = lib.mkOption {
      type = lib.types.str;
      default = "root";
      description = "User to run the Cribl Edge service as.";
    };

    serviceGroup = lib.mkOption {
      type = lib.types.str;
      default = "wheel";
      description = "Group to run the Cribl Edge service as.";
    };

    standalone = {
      configFiles = lib.mkOption {
        type = lib.types.attrsOf lib.types.lines;
        default = { };
        description = ''
          Declarative Cribl config files, keyed by path relative to
          <dataDir>/local/edge/ (the Edge-mode config tree that Cribl Edge
          merges over default/edge/ — NOT Stream's local/cribl/, which Edge
          ignores for I/O config). Installed on every activation.
        '';
        example = lib.literalExpression ''
          {
            "inputs.yml" = "inputs: ...";
            "outputs.yml" = "outputs: ...";
            "pipelines/llm_logs/conf.yml" = "output: default ...";
          }
        '';
      };
    };

    packs = lib.mkOption {
      type = lib.types.attrsOf lib.types.package;
      default = { };
      description = ''
        Cribl Edge packs to deploy declaratively.
        Key = pack name, value = derivation containing pack files.
        Use fetchzip with extension = "tar.gz" for .crbl files.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # Always ensure dataDir + logs subdir exist with correct ownership so the
    # launchd job can write, whether or not any packs are declared, and
    # install the declarative config files.
    #
    # extraActivation, NOT postActivation: nix-darwin's activation order is
    # preActivation → extraActivation → etc → defaults → launchd →
    # postActivation. Cribl does not hot-reload config files written from
    # outside its own API, so config must be on disk BEFORE the launchd phase
    # (re)starts the daemon. With postActivation, every plist-triggered
    # restart came up on the previous generation's config, and a config-only
    # change never reached the running daemon at all until the next reboot.
    system.activationScripts.extraActivation.text = ''
      /bin/mkdir -p "${cfg.dataDir}/logs"
      /usr/sbin/chown -R "${cfg.serviceUser}:${cfg.serviceGroup}" "${cfg.dataDir}"
      ${standaloneConfigInstall}
      /bin/rm -f "${cfg.dataDir}/logs/cribl-stdout.log"
      ${prunePacksScript}/bin/cribl-prune-packs "${cfg.dataDir}" ${lib.escapeShellArgs (lib.attrNames cfg.packs)}
      ${lib.optionalString (cfg.packs != { }) (
        lib.concatStringsSep "\n" (
          lib.mapAttrsToList (name: src: ''
            ${deployPackScript}/bin/cribl-deploy-pack ${name} ${src} ${cfg.dataDir} ${cfg.serviceUser} ${cfg.serviceGroup}
          '') cfg.packs
        )
      )}
    '';

    launchd.daemons.cribl-edge.serviceConfig = {
      Label = "com.nix-darwin.cribl-edge";
      # The trampoline waits for /nix/store: at boot launchd spawns this job before
      # the store volume is mounted, and it does not retry a job whose program is
      # missing. KeepAlive only covers restarts after an exit.
      ProgramArguments = launchdTrampolineArgs "cribl-edge" [
        "${cfg.package}/opt/cribl/bin/cribl"
        "server"
      ];
      RunAtLoad = true;
      KeepAlive = true;
      # launchd sends SIGTERM to stop the daemon, waits ExitTimeOut seconds, then
      # sends SIGKILL. Cribl Edge completes its own shutdown in about 3 seconds, so
      # 10 lets it exit cleanly and caps how long a stop, restart or shutdown
      # waits on it.
      ExitTimeOut = 10;
      ThrottleInterval = 10;
      UserName = cfg.serviceUser;
      GroupName = cfg.serviceGroup;
      WorkingDirectory = cfg.dataDir;
      # stdout repeats what Cribl already writes to its own rotated logs under
      # log/; stderr keeps the FATAL traces and early-boot errors.
      StandardOutPath = "/dev/null";
      StandardErrorPath = "${cfg.dataDir}/logs/cribl-stderr.log";
      EnvironmentVariables = {
        # Cribl keeps its state in the volume directory; without it, it would write
        # into the store path.
        CRIBL_VOLUME_DIR = cfg.dataDir;
        CRIBL_HOME = "${cfg.package}/opt/cribl";
        # Inert to Cribl: a changed hash changes the plist when the config changes.
        CRIBL_DECLARED_CONFIG_SHA256 = declaredConfigSha;
        # Let the codex/gemini pack file inputs resolve their
        # $CODEX_HOME/$GEMINI_HOME transcript paths from the Edge process env.
        CODEX_HOME = "${userConfig.user.homeDir}/.codex";
        GEMINI_HOME = userConfig.user.homeDir;
      };
    };

    # Edge ships all Mac-origin telemetry; if it crash-loops into launchd's
    # penalty box a config-unchanged `darwin-rebuild switch` won't restart it
    # and ingestion goes dark silently. Self-heal it after every activation.
    # See modules/darwin/launchd-self-heal.nix + docs/LAUNCHD-SELF-HEAL.md.
    services.launchdSelfHeal.labels = [ "com.nix-darwin.cribl-edge" ];

    # Force the running daemon onto the just-installed config. extraActivation
    # writes local/edge/*.yml before the launchd phase, but the launchd phase
    # does not reliably restart Edge on the plist sha change, and a running Edge
    # autosaves stale in-memory config over local/edge/ — so config changes
    # never reached the daemon. This runs AFTER the launchd phase (current-gen
    # plist loaded) and restarts only when the declared config/packs actually
    # changed. See the script header for the full rationale.
    system.activationScripts.postActivation.text = ''
      ${./scripts/cribl-edge-restart-on-change.sh} "${cfg.dataDir}" "${declaredConfigSha}" "com.nix-darwin.cribl-edge" "${cfg.serviceUser}:${cfg.serviceGroup}"
    '';
  };
}
