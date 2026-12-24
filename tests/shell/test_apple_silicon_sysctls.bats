#!/usr/bin/env bats

SCRIPT_UNDER_TEST="$BATS_TEST_DIRNAME/../../modules/darwin/scripts/apple-silicon-sysctls.sh"

setup() {
  CLUSTER_USER=$(id -un)
  export CLUSTER_USER CLUSTER_LINK_STATE="$BATS_TEST_TMPDIR/link-state" CALLS="$BATS_TEST_TMPDIR/calls"
  mkdir "$BATS_TEST_TMPDIR/bin"
  stub sudo 'echo "$*" >>"$CALLS"; exit "${SUDO_EXIT:-0}"'
  # The login session exists only after the first wait.
  stub launchctl '[ "$*" = "print gui/$(id -u)" ] && grep -q waited "$CALLS" 2>/dev/null'
  stub sleep 'echo waited >>"$CALLS"'
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

stub() {
  printf '#!%s\n%s\n' "$BASH" "$2" >"$BATS_TEST_TMPDIR/bin/$1"
  chmod +x "$BATS_TEST_TMPDIR/bin/$1"
}

@test "a restart in cluster mode activates the normal profile as the user, after the login" {
  echo up >"$CLUSTER_LINK_STATE"
  run bash -euo pipefail "$SCRIPT_UNDER_TEST"
  [ "$status" -eq 0 ]
  [ "$(cat "$CALLS")" = "waited
-H -u $CLUSTER_USER /etc/mac-cluster/home/activate --driver-version 1" ]
}

@test "a failed activation is reported and does not fail the job" {
  echo up >"$CLUSTER_LINK_STATE"
  export SUDO_EXIT=1
  run bash -euo pipefail "$SCRIPT_UNDER_TEST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"WARN"*"mac-cluster off"* ]]
}

@test "nothing is activated outside cluster mode or without a cluster" {
  echo down >"$CLUSTER_LINK_STATE"
  run bash -euo pipefail "$SCRIPT_UNDER_TEST"
  [ "$status" -eq 0 ]
  unset CLUSTER_LINK_STATE CLUSTER_USER
  run bash -euo pipefail "$SCRIPT_UNDER_TEST"
  [ "$status" -eq 0 ]
  [ ! -e "$CALLS" ]
}
