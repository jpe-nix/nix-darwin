# Cluster rebuild gate — an activation leaves a running cluster alone.
#
# `darwin-rebuild switch` and a direct `/nix/var/nix/profiles/system/activate` run on a clustered host too, but
# without the parts that would end the running model: the cluster link, the GPU memory limit and the deletion of
# containers, and with the user's cluster profile in place of the normal one (see
# ./scripts/cluster-rebuild-gate-activation.sh). The first activation after the cluster catches up.
#
# The gate refuses only while it cannot tell: a rank runs without an armed link, because the cluster is starting or
# stopping, or a state file is unreadable (see ./scripts/cluster-rebuild-gate.sh). State is read live on every call;
# no marker is written, because a marker outliving the cluster would block or thin out every later rebuild.
#
# KNOWN SEMANTICS — the profile moves before activation runs. `darwin-rebuild
# switch` does `nix-env -p /nix/var/nix/profiles/system --set` and only THEN
# runs the activate script this gate lives in, so a refusal leaves the system
# profile pointing at the new generation while the running system stays on the
# old one. Nothing about the live rank changes (which is the entire point), but
# the next boot will come up on the new generation. That is acceptable rather
# than accidental: a boot is itself a teardown, so the generation change lands
# on a host with no rank on it. Anyone chasing "the profile says one thing and
# the running system says another" after a refusal is looking at this, not at a
# failed rebuild.
#
# Enabled wherever the Thunderbolt cluster link is configured — a host with no
# cluster link can never have a rank, so it needs no gate.
{
  lib,
  config,
  pkgs,
  ...
}:

let
  userConfig = import ../../lib/user-config.nix;

  rankLivePkg = pkgs.writeShellApplication {
    name = "mlx-cluster-rank-live";
    text = builtins.readFile ./scripts/mlx-cluster-rank-live.sh;
  };

  gatePkg = pkgs.writeShellApplication {
    name = "cluster-rebuild-gate";
    runtimeEnv.MLX_CLUSTER_RANK_LIVE_BIN = lib.getExe rankLivePkg;
    # Cluster state lives under the primary user's home, the same value
    # cluster-link-prep passes to its root-side helper.
    runtimeEnv.CLUSTER_USER_HOME = userConfig.user.homeDir;
    text = builtins.readFile ./scripts/cluster-rebuild-gate.sh;
  };

  # A file of its own, because nix-darwin lints the whole activation script and
  # takes a function named like a command for a mistake.
  activationSnippet = ''
    # shellcheck source=/dev/null
    . ${
      pkgs.writeText "cluster-rebuild-gate-activation" (
        lib.replaceStrings [ "@gate@" "@home@" ] [ (lib.getExe gatePkg) userConfig.user.homeDir ] (
          builtins.readFile ./scripts/cluster-rebuild-gate-activation.sh
        )
      )
    }
  '';
in
{
  # Declared unconditionally (options always are) so any consumer can reference
  # the detector without depending on the gate being enabled — there must stay
  # exactly one definition of "a rank is live", whoever is asking.
  options.system.clusterRebuildGate.rankLivePackage = lib.mkOption {
    type = lib.types.package;
    default = rankLivePkg;
    readOnly = true;
    description = "The built mlx-cluster-rank-live derivation, for other modules that must ask the same question the gate asks.";
  };

  options.system.clusterRebuildGate.gatePkg = lib.mkOption {
    type = lib.types.package;
    default = gatePkg;
    readOnly = true;
    description = "The built cluster-rebuild-gate derivation for other modules to reuse.";
  };

  config = lib.mkIf config.system.clusterLinkPrep.enable {
    # mkOrder 50 runs ahead of mkBefore (500). Several modules here already
    # use mkBefore for preActivation and their relative order is merge order,
    # not a guarantee; the refusal must land before any of them has touched
    # the machine. See ./scripts/cluster-rebuild-gate-activation.sh for why
    # the snippet exits explicitly rather than relying on `set -e`.
    system.activationScripts.preActivation.text = lib.mkOrder 50 activationSnippet;

    # On PATH so the same detection an operator asks about ("why did my rebuild
    # refuse?") is the detection the gate used, rather than a second opinion.
    environment.systemPackages = [ rankLivePkg ];
  };
}
