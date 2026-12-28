{ lib, pkgs, ... }:

let
  userConfig = import ../../lib/user-config.nix;
in
{
  # ============================================================================
  # Determinate Nix Integration
  # ============================================================================
  # Official module — automatically sets nix.enable = false and manages
  # /etc/nix/nix.custom.conf + /etc/determinate/config.json declaratively.
  determinateNix = {
    enable = true;

    # ============================================================================
    # Nix Store Settings (written to /etc/nix/nix.custom.conf)
    # ============================================================================
    customSettings = {
      # Minimum free disk space (bytes) before Nix triggers GC during builds
      # 1 GiB — if free space drops below this mid-build, Nix GCs until max-free
      # Default: 0 (disabled)
      min-free = 1073741824;

      # Target free disk space (bytes) after min-free triggers GC
      # 5 GiB — Nix collects garbage until this much space is free
      # Default: unlimited
      max-free = 5368709120;

      # Allow the primary user to use flake-level nixConfig (extra-substituters, etc.)
      # Security: equivalent to root for Nix store operations — appropriate for
      # single-user macOS workstation where the primary user already has sudo
      trusted-users = [
        "root"
        userConfig.user.name
      ];

      # Publishers' binary caches, avoid building from source:
      # devenv for the nix-ai devShells, numtide for the agent CLIs (llm-agents.nix)
      extra-substituters = [
        "https://devenv.cachix.org"
        "https://cache.numtide.com"
      ];
      extra-trusted-public-keys = [
        "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
        "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      ];

      # Parallelism caps: evaluation and builds otherwise take every core
      # (Determinate Nix defaults: eval-cores = 0, max-jobs = auto), which stalls the UI.
      eval-cores = 4;
      max-jobs = 2;
      cores = 4;

      # -- Defaults left commented for awareness --
      # keep-build-log = true;       # Retain build logs for debugging
      # keep-derivations = true;     # Keep .drv files (needed for nix log)
      # keep-outputs = true;         # Keep outputs reachable from installed packages
    };

    # ============================================================================
    # Determinate Nixd Garbage Collector
    # ============================================================================
    # Built-in to determinate-nixd — no launchd daemon needed.
    # Automatic mode targets: 30GB minimum free, 5-20% steady-state free,
    # urgent cleanup below 5% free.
    determinateNixd = {
      garbageCollector = {
        # "automatic" — determinate-nixd manages GC in the background
        # "disabled" — no automatic GC (manual only: nix-collect-garbage -d)
        strategy = "automatic";
      };
    };
  };

  # ============================================================================
  # Scheduled Generation and GC Root Pruning (LaunchDaemon)
  # ============================================================================
  # determinateNixd's reactive GC only collects *unreferenced* store paths.
  # Old system and user profile generations, `result` links and direnv shells
  # are GC roots, so each one keeps its whole closure alive. nh removes the ones
  # older than 14 days and then collects; direnv builds a removed shell again on
  # the next visit.
  # nix.gc.automatic cannot be used because Determinate Nix sets nix.enable = false.
  # Runs as root on Sunday at 3:15am.
  launchd.daemons.nix-gc = {
    # nh calls `nix store gc`.
    path = [ "/nix/var/nix/profiles/default/bin" ];
    serviceConfig = {
      Label = "org.nixos.gc";
      ProgramArguments = [
        "${pkgs.nh}/bin/nh"
        "clean"
        "all"
        "--keep-since"
        "14d"
      ];
      StartCalendarInterval = [
        {
          Weekday = 0; # 0 = Sunday per launchd.plist(5); both 0 and 7 are Sunday, 0 is conventional
          Hour = 3;
          Minute = 15;
        }
      ];
      RunAtLoad = false;
      UserName = "root";
      GroupName = "wheel";
    };
  };

  # ============================================================================
  # Adopt the Determinate installer's stock /etc/nix/nix.custom.conf
  # ============================================================================
  # On a brand-new machine the Determinate Nix installer writes a stock
  # nix.custom.conf (two comment lines) that nix-darwin's /etc collision check
  # does not recognize, aborting the FIRST activation with "Unexpected files
  # in /etc" (hit on jevans-ms 2026-07-02). Listing the stock file's hash lets
  # activation adopt and overwrite it automatically — no manual rename step on
  # fresh installs. If a future installer version changes the stock content,
  # append its sha256 here (shasum -a 256 /etc/nix/nix.custom.conf).
  environment.etc."nix/nix.custom.conf".knownSha256Hashes = [
    "3bd68ef979a42070a44f8d82c205cfd8e8cca425d91253ec2c10a88179bb34aa"
  ];

  # ============================================================================
  # Home-manager compatibility workaround
  # ============================================================================
  # home-manager's darwin module accesses nix.package even when nix is disabled
  # See: https://github.com/nix-community/home-manager/issues/4026
  nix.package = lib.mkForce pkgs.nix;
}
