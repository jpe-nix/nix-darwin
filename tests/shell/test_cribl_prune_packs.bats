#!/usr/bin/env bats

setup() {
  SCRIPT="$BATS_TEST_DIRNAME/../../modules/darwin/apps/scripts/cribl-edge-prune-packs.sh"
  DATA="$BATS_TEST_TMPDIR/data"
  mkdir -p "$DATA"/default/{edge,by-hand,kept,old}
  touch "$DATA"/default/{kept,old}/.nix-store-path
  echo '{"name":"x","dependencies":{"edge":"e","by-hand":"b","kept":"k","old":"o"}}' > "$DATA/package.json"
}

@test "removes only packs that Nix installed and no longer declares" {
  run bash -euo pipefail "$SCRIPT" "$DATA" kept
  [ "$status" -eq 0 ]
  [ "$(ls "$DATA/default" | tr '\n' ' ')" = "by-hand edge kept " ]
  [ "$(jq -c . "$DATA/package.json")" = '{"name":"x","dependencies":{"edge":"e","by-hand":"b","kept":"k"}}' ]
}

@test "removes every Nix pack when none is declared" {
  run bash -euo pipefail "$SCRIPT" "$DATA"
  [ "$status" -eq 0 ]
  [ "$(ls "$DATA/default" | tr '\n' ' ')" = "by-hand edge " ]
}
