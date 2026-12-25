#!/usr/bin/env bats
#
# The rebuild gate and the rank-live detection behind it, exercised against a
# stub launchctl. These assert BEHAVIOUR (exit status + the decision that was
# logged), not the presence of a string in a source file — a gate that stops
# refusing is the failure worth catching.

SCRIPTS="$BATS_TEST_DIRNAME/../../modules/darwin/scripts"

# Stubs get the shebang of the bash actually running the suite. `/usr/bin/env`
# is NOT available in the Nix build sandbox these tests run in, and a stub that
# fails to exec looks exactly like a launchctl that answered "no" — which
# silently turned every live-rank case into an undetermined one.
write_stub() {
  local path="$1"
  printf '#!%s\n' "$(command -v bash)" > "$path"
  cat >> "$path"
  chmod +x "$path"
}

setup() {
  STUB_DIR="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$STUB_DIR"

  # Stub launchctl. LAUNCHCTL_MODE selects the machine state under test:
  #   running     — the rank agent is up
  #   stopped     — the domain exists, the rank agent is not running
  #   no-session  — there is no gui/<uid> domain at all
  write_stub "$STUB_DIR/launchctl" << 'STUB'
target="$2"
case "$LAUNCHCTL_MODE" in
  no-session) exit 113 ;;
  running)
    case "$target" in
      */dev.mlx-cluster.rank) echo "  state = running"; exit 0 ;;
      *) exit 0 ;;
    esac
    ;;
  stopped)
    case "$target" in
      */dev.mlx-cluster.rank) echo "  state = not running"; exit 0 ;;
      *) exit 0 ;;
    esac
    ;;
esac
exit 0
STUB

  export MLX_CLUSTER_LAUNCHCTL_BIN="$STUB_DIR/launchctl"
  export MLX_CLUSTER_GUI_UID=501

  # The gate reads cluster state under the primary user's home. An empty home is
  # a host whose cluster link was never brought up.
  export CLUSTER_USER_HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$CLUSTER_USER_HOME"

  # The gate invokes the detector as one executable path, exactly as the module
  # wires it, so the seam under test is the real one.
  write_stub "$STUB_DIR/rank-live" << STUB
exec bash -euo pipefail "$SCRIPTS/mlx-cluster-rank-live.sh"
STUB
  export MLX_CLUSTER_RANK_LIVE_BIN="$STUB_DIR/rank-live"
}

rank_live() {
  run bash -euo pipefail "$SCRIPTS/mlx-cluster-rank-live.sh"
}

gate() {
  run bash -euo pipefail "$SCRIPTS/cluster-rebuild-gate.sh"
}

# Writes the link state the gate reads. $1 is the link-state value. $2, when
# given, is the peer-state.json body; without it, peer-state.json is absent.
cluster_state() {
  local dir="$CLUSTER_USER_HOME/Library/Application Support/mlx-cluster"
  mkdir -p "$dir"
  printf '%s\n' "$1" > "$dir/link-state"
  if [ "$#" -ge 2 ]; then
    printf '%s\n' "$2" > "$dir/peer-state.json"
  fi
}

# The two properties below live in how the activation script is ASSEMBLED, not
# in what the gate does when it runs, so no behavioural test above can see
# them. They are asserted against the source because this repo's `nix flake
# check` deliberately passes no darwinConfigurations (checks run on a Linux
# runner, source-only), so a generated-text assertion would never execute —
# and a check that cannot run is worse than none.

@test "the gate is ordered ahead of every other preActivation chunk" {
  # mkBefore (500) only orders against the default block; several modules here
  # already use mkBefore, and their relative order is merge order. Behind one
  # of them, the gate would refuse only after that chunk changed the machine.
  run grep -F "lib.mkOrder 50 activationSnippet" \
    "$BATS_TEST_DIRNAME/../../modules/darwin/cluster-rebuild-gate.nix"
  [ "$status" -eq 0 ]
}

# Runs the activation snippet with a gate that answers $1 with exit code $2, then the commands in $3.
activation() {
  local snippet="$BATS_TEST_TMPDIR/snippet.sh"
  write_stub "$STUB_DIR/gate" <<< "echo 'cluster-rebuild-gate: $1'; exit $2"
  sed "s|@gate@|$STUB_DIR/gate|; s|@home@|$CLUSTER_USER_HOME|g; s|/etc/mac-cluster/home|$BATS_TEST_TMPDIR/build|" \
    "$SCRIPTS/cluster-rebuild-gate-activation.sh" > "$snippet"
  printf '%s\n' "$3" >> "$snippet"
  write_stub "$STUB_DIR/sudo" <<< 'echo "ran: $*"'
  write_stub "$STUB_DIR/launchctl" <<< 'echo "launchctl $*"'
  PATH="$STUB_DIR:$PATH" run bash "$snippet"
}

STEPS='
diff /dev/null /Library/LaunchDaemons/com.nix-darwin.cluster-link-prep.plist &> /dev/null && echo "link stays"
diff /dev/null /Library/LaunchDaemons/dev.local.set-iogpu-wired-limit.plist &> /dev/null && echo "limit stays"
diff /dev/null /Library/LaunchDaemons/com.nix-darwin.other.plist &> /dev/null || echo "other service differs"
echo "clustered=${CLUSTERED:-}"
launchctl asuser 501 sudo --user=me -- launchctl print gui/501/com.apple.container.apiserver
sudo -u me -- /nix/store/x/bin/container prune
sudo -u me -- /nix/store/x/bin/container ls --all --quiet
sudo -u me -- /nix/store/x/bin/container system status'

@test "a refusal ends the activation although it runs without set -e" {
  activation "REFUSING to activate" 1 'echo "went on"'
  [ "$status" -eq 1 ]
  [[ "$output" != *"went on"* ]]
}

@test "while clustered the activation leaves the link, the memory limit and the containers alone" {
  activation "ALLOWING WHILE CLUSTERED" 0 "$STEPS"
  [ "$status" -eq 0 ]
  [ "${lines[*]:1}" = "link stays limit stays other service differs clustered=1 ran: -u me -- /nix/store/x/bin/container system status" ]
}

PROFILE='launchctl asuser 501 sudo -u me --set-home /nix/store/x-activation-me; launchctl load -w other
echo "expected at the end: ${hmExpected:-the normal profile}"'

@test "while clustered the user gets the cluster profile, unless the shared model's own service differs" {
  local build="$BATS_TEST_TMPDIR/build/specialisation/cluster" agents="$CLUSTER_USER_HOME/Library/LaunchAgents"
  mkdir -p "$CLUSTER_USER_HOME/.local/state/home-manager/gcroots"
  ln -s /live-generation "$CLUSTER_USER_HOME/.local/state/home-manager/gcroots/current-home"
  activation "ALLOWING WHILE CLUSTERED" 0 "$PROFILE"
  [ "${lines[1]}" = "cluster-rebuild-gate: the user profile waits for mac-cluster off" ]
  [ "${lines[2]}" = "launchctl load -w other" ]
  [ "${lines[3]}" = "expected at the end: /live-generation" ]

  mkdir -p "$build/LaunchAgents" "$agents"
  write_stub "$build/activate" <<< true
  activation "ALLOWING WHILE CLUSTERED" 0 "$PROFILE"
  [ "${lines[1]}" = "launchctl asuser 501 sudo -u me --set-home $build/activate --driver-version 1" ]
  [ "${lines[3]}" = "expected at the end: $(readlink -f "$build")" ]

  echo old > "$agents/dev.mlx-cluster.rank.plist"
  echo new > "$build/LaunchAgents/dev.mlx-cluster.rank.plist"
  activation "ALLOWING WHILE CLUSTERED" 0 "$PROFILE"
  [[ "${lines[1]}" == *"waits for mac-cluster off" ]]
}

@test "without a cluster the activation runs every step" {
  activation "ALLOWING" 0 "$STEPS"
  [ "${lines[1]}" = "other service differs" ]
  [ "${lines[2]}" = "clustered=" ]
  [ "$(grep -c '^ran: ' <<< "$output")" = 3 ]
}

@test "the stubs actually execute — a dead stub would fake every answer" {
  # Without this, a stub that cannot exec (wrong shebang for the environment)
  # returns non-zero for every query, which reads as "launchctl says no" and
  # turns the live-rank cases into passing undetermined ones.
  run env LAUNCHCTL_MODE=running "$STUB_DIR/launchctl" print gui/501/dev.mlx-cluster.rank
  [ "$status" -eq 0 ]
  [[ "$output" == *"state = running"* ]]
}

@test "rank-live reports LIVE (0) when the rank agent is running" {
  LAUNCHCTL_MODE=running rank_live
  [ "$status" -eq 0 ]
  [[ "$output" == *"LIVE"* ]]
}

@test "rank-live reports NOT LIVE (1) when the rank agent is stopped" {
  LAUNCHCTL_MODE=stopped rank_live
  [ "$status" -eq 1 ]
  [[ "$output" == *"NOT LIVE"* ]]
}

@test "rank-live reports UNDETERMINED (2) when there is no GUI launchd domain" {
  LAUNCHCTL_MODE=no-session rank_live
  [ "$status" -eq 2 ]
  [[ "$output" == *"UNDETERMINED"* ]]
}

@test "rank-live reports UNDETERMINED (2) when no console user owns a session" {
  MLX_CLUSTER_GUI_UID=0 LAUNCHCTL_MODE=running rank_live
  [ "$status" -eq 2 ]
  [[ "$output" == *"UNDETERMINED"* ]]
}

@test "gate REFUSES while a rank is live without an armed link, and names the way on" {
  LAUNCHCTL_MODE=running gate
  [ "$status" -eq 1 ]
  [[ "$output" == *"REFUSING"*"a cluster rank is live"* ]]
  [[ "$output" == *"mac-cluster off"* ]]
}

@test "gate ALLOWS and logs the undetermined case rather than passing silently" {
  LAUNCHCTL_MODE=no-session gate
  [ "$status" -eq 0 ]
  [[ "$output" == *"ALLOWING"* ]]
  [[ "$output" == *"UNDETERMINED"* ]]
}

@test "gate ALLOWS WHILE CLUSTERED when the link is up and armed, with or without a local rank" {
  cluster_state up '{"armed": true, "wired_ok": true, "halted_cause": null}'
  # The rank runs as an agent on one Mac only.
  for mode in running stopped; do
    LAUNCHCTL_MODE=$mode gate
    [ "$status" -eq 0 ]
    [[ "$output" == *"ALLOWING WHILE CLUSTERED"* ]]
  done
}

@test "gate ALLOWS when link-state is up but peer-state reports not armed" {
  cluster_state up '{"armed": false, "wired_ok": true, "halted_cause": null}'
  LAUNCHCTL_MODE=stopped gate
  [ "$status" -eq 0 ]
  [[ "$output" == *"ALLOWING"* ]]
}

@test "gate ALLOWS when link-state is down, even with peer-state armed" {
  cluster_state down '{"armed": true}'
  LAUNCHCTL_MODE=stopped gate
  [ "$status" -eq 0 ]
  [[ "$output" == *"ALLOWING"* ]]
}

@test "gate ALLOWS when link-state is absent, even with peer-state armed" {
  local dir="$CLUSTER_USER_HOME/Library/Application Support/mlx-cluster"
  mkdir -p "$dir"
  printf '%s\n' '{"armed": true}' > "$dir/peer-state.json"
  LAUNCHCTL_MODE=stopped gate
  [ "$status" -eq 0 ]
  [[ "$output" == *"ALLOWING"* ]]
}

@test "gate REFUSES when link-state is up and peer-state.json is unreadable" {
  cluster_state up
  LAUNCHCTL_MODE=stopped gate
  [ "$status" -eq 1 ]
  [[ "$output" == *"REFUSING"* ]]
  [[ "$output" == *"cannot be read"* ]]
}

@test "gate REFUSES when link-state is up and peer-state.json is not valid JSON" {
  cluster_state up '{"armed": tr'
  LAUNCHCTL_MODE=stopped gate
  [ "$status" -eq 1 ]
  [[ "$output" == *"not a JSON object"* ]]
}

@test "gate REFUSES when link-state is up and armed is a string, not a boolean" {
  cluster_state up '{"armed": "true"}'
  LAUNCHCTL_MODE=stopped gate
  [ "$status" -eq 1 ]
  [[ "$output" == *"true or false"* ]]
}

@test "gate REFUSES when peer-state.json holds more than one armed key" {
  cluster_state up '{"armed": false, "nested": {"armed": true}}'
  LAUNCHCTL_MODE=stopped gate
  [ "$status" -eq 1 ]
  [[ "$output" == *"exactly one armed key"* ]]
}

@test "gate REFUSES when link-state holds an unrecognised value" {
  cluster_state sideways
  LAUNCHCTL_MODE=stopped gate
  [ "$status" -eq 1 ]
  [[ "$output" == *"unrecognised"* ]]
}

@test "gate REFUSES when the primary user home is not a directory" {
  CLUSTER_USER_HOME="$BATS_TEST_TMPDIR/no-such-home" LAUNCHCTL_MODE=stopped gate
  [ "$status" -eq 1 ]
  [[ "$output" == *"REFUSING"* ]]
}

@test "gate aborts when no home is injected, rather than reading HOME" {
  unset CLUSTER_USER_HOME
  LAUNCHCTL_MODE=stopped gate
  [ "$status" -ne 0 ]
  [[ "$output" == *"CLUSTER_USER_HOME not set"* ]]
}
