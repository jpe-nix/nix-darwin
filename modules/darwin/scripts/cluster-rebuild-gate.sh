# shellcheck shell=bash
# Pre-activation gate: says whether an activation may run, and whether this host is clustered.
#
# Runs first in `system.activationScripts.preActivation`, so it covers `darwin-rebuild switch` and a direct
# `/nix/var/nix/profiles/system/activate` alike. The comin confirmer and other callers read only the exit code.
#
#   not clustered           exit 0, "ALLOWING"
#   clustered               exit 0, "ALLOWING WHILE CLUSTERED": the activation snippet leaves the cluster's parts alone
#   cannot tell, or a rank
#   without an armed link   exit 1, "REFUSING": the cluster is starting or stopping, or its state is unreadable
#
# A host is clustered when link-state reads `up` and peer-state.json reports `"armed": true`. Both files sit in
# the cluster state directory under CLUSTER_USER_HOME.
#
# Environment:
#   MLX_CLUSTER_RANK_LIVE_BIN  path to mlx-cluster-rank-live (injected by the
#                              module; a test seam otherwise)
#   CLUSTER_USER_HOME          home directory of the primary user, which holds
#                              the cluster state directory (injected by the
#                              module; a test seam otherwise)

rank_live_bin="${MLX_CLUSTER_RANK_LIVE_BIN:?MLX_CLUSTER_RANK_LIVE_BIN not set}"
user_home="${CLUSTER_USER_HOME:?CLUSTER_USER_HOME not set}"
state_dir="$user_home/Library/Application Support/mlx-cluster"
link_file="$state_dir/link-state"
peer_file="$state_dir/peer-state.json"

# Parsed with bash built-ins only. peer-state.json is checked for the shape the
# gate reads, not for full JSON validity.
object_re='^[[:space:]]*[{].*[}][[:space:]]*$'
armed_key='"armed"'
armed_re='"armed"[[:space:]]*:[[:space:]]*(true|false)[[:space:]]*[,}]'

refuse() {
  echo "cluster-rebuild-gate: REFUSING to activate — $1." >&2
  echo "cluster-rebuild-gate: Rebuild when the cluster has started, or after mac-cluster off. There is no override." >&2
  exit 1
}

rc=0
"$rank_live_bin" || rc=$?

case "$rc" in
  0) rank_note="a cluster rank is live on this host" ;;
  1)
    rank_note="no cluster rank is live on this host"
    ;;
  *)
    # Treated as not-clustered, and SAID so rather than folded silently into
    # the line above: a rank cannot run without the GUI domain that hosts it,
    # so this is the right call, but a reader deserves to know the gate
    # allowed on an unanswered question rather than on a measured "stopped".
    rank_note="cluster state UNDETERMINED (rc=$rc, no GUI launchd domain to ask); a rank cannot be running without one"
    ;;
esac

if [ ! -d "$user_home" ]; then
  refuse "CLUSTER_USER_HOME is not a directory, so cluster state cannot be read"
fi

if [ ! -e "$link_file" ] && [ ! -L "$link_file" ]; then
  link_note="link-state file absent, so no cluster link is up"
elif ! link_state="$(< "$link_file")"; then
  refuse "link-state cannot be read"
elif [ "$link_state" = "down" ]; then
  link_note="link-state down"
elif [ "$link_state" = "up" ]; then
  if ! peer_state="$(< "$peer_file")"; then
    refuse "link-state is up and peer-state.json cannot be read"
  fi
  if ! [[ $peer_state =~ $object_re ]]; then
    refuse "link-state is up and peer-state.json is not a JSON object"
  fi
  stripped="${peer_state//"$armed_key"/}"
  if (( ${#peer_state} - ${#stripped} != ${#armed_key} )); then
    refuse "link-state is up and peer-state.json does not hold exactly one armed key"
  fi
  if ! [[ $peer_state =~ $armed_re ]]; then
    refuse "link-state is up and peer-state.json armed is not a true or false literal"
  fi
  if [ "${BASH_REMATCH[1]}" = "true" ]; then
    echo "cluster-rebuild-gate: ALLOWING WHILE CLUSTERED — link-state up and peer-state armed; the cluster's own parts stay as they are."
    exit 0
  fi
  link_note="link-state up and peer-state armed is false"
else
  refuse "link-state holds an unrecognised value"
fi

if [ "$rc" = 0 ]; then
  refuse "a cluster rank is live, but $link_note"
fi

echo "cluster-rebuild-gate: ALLOWING — $rank_note; $link_note."
