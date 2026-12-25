# shellcheck shell=bash
# The preActivation snippet that runs the cluster rebuild gate. Substituted
# into the activation script by ../cluster-rebuild-gate.nix, which substitutes
# the built gate's store path and the primary user's home.
#
# THE `|| exit 1` IS THE WHOLE POINT, and it is not redundant with `set -e`.
# Activation in this repo runs `set +e` deliberately, so that a non-zero exit
# from something like `launchctl asuser` cannot abort a deploy half-applied.
# A gate that merely exited non-zero would therefore be IGNORED: it would print
# a refusal, the rebuild would carry on regardless, and the log would read
# exactly like a working guard. Exiting explicitly does not depend on `set -e`
# being in force at this point.
#
# Stopping here is safe. This snippet is ordered ahead of every other
# activation step, so nothing has been applied yet — a refusal leaves the
# running system untouched rather than half-built.
cluster_verdict="$(@gate@)" || exit 1
printf '%s\n' "$cluster_verdict"

if [[ $cluster_verdict == *"ALLOWING WHILE CLUSTERED"* ]]; then
  # Read by the activation of the GPU memory limit, which the cluster raises while it runs, and of the link.
  export CLUSTERED=1

  # nix-darwin restarts a service whose installed file differs from the new one. No difference means the running
  # service and its file stay, so the first activation after the cluster finds the difference and catches up.
  diff() {
    case "${2:-}" in
      /Library/LaunchDaemons/com.nix-darwin.cluster-link-prep.plist | \
        /Library/LaunchDaemons/dev.local.set-iogpu-wired-limit.plist)
        return 0
        ;;
    esac
    command diff "$@"
  }

  # The container module deletes every container that no configuration names. While clustered these hold the
  # work of the shared model, so it sees none.
  sudo() {
    case "$*" in
      *"/bin/container prune" | *"/bin/container ls --all --quiet") return 0 ;;
    esac
    command sudo "$@"
  }

  # The user's normal profile would stop the shared model and start the normal servers. The cluster profile of the
  # same build runs instead, or none when the shared model's own service differs: `mac-cluster off` then brings it.
  # ../hm-activation-assert.nix checks at the end that the profile in hmExpected is live.
  launchctl() {
    local build=/etc/mac-cluster/home rank=LaunchAgents/dev.mlx-cluster.rank.plist
    local cluster=$build/specialisation/cluster
    # The container module cuts the service's path at its space, takes the service for a stale one and ends it together
    # with every running container. Without an answer it leaves the service alone.
    [[ ${!#} != */com.apple.container.apiserver ]] || return 0
    if [[ ${!#} != /nix/store/*-activation-* ]]; then
      command launchctl "$@"
    elif [ ! -x "$cluster/activate" ] || { [ -e "@home@/Library/$rank" ] && ! cmp -s "$cluster/$rank" "@home@/Library/$rank"; }; then
      echo "cluster-rebuild-gate: the user profile waits for mac-cluster off" >&2
      export hmExpected; hmExpected="$(readlink -f "@home@/.local/state/home-manager/gcroots/current-home")"
    else
      export hmExpected; hmExpected="$(readlink -f "$cluster")"
      command launchctl "${@:1:$#-1}" "$cluster/activate" --driver-version 1 >&2
    fi
  }
fi
