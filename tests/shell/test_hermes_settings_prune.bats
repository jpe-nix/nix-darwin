#!/usr/bin/env bats
# A setting that Nix stops declaring leaves Hermes's config.yaml; what Hermes or a person wrote stays.

setup() {
  cd "$BATS_TEST_TMPDIR"
  echo '{"model":{"default":"a"},"cron":{"model":"b","jobs":1}}' > last.json
  echo '{"model":{"default":"a"},"cron":{"jobs":1}}' > declared.json
}

# $1: the live file before the step, $2: the file expected after it, both JSON.
expect() {
  echo "$1" > config.yaml
  python3 "$BATS_TEST_DIRNAME/../../hosts/common/scripts/hermes-settings-prune.py" declared.json last.json config.yaml
  [ "$(yq -o=json -I=0 '.' config.yaml)" = "$2" ]
}

@test "a setting no longer declared goes while its value is the declared one" {
  expect '{"model":{"default":"a"},"cron":{"model":"b","jobs":1}}' '{"model":{"default":"a"},"cron":{"jobs":1}}'
}

@test "a setting no longer declared stays when its value was changed" {
  expect '{"cron":{"model":"changed","jobs":1}}' '{"cron":{"model":"changed","jobs":1}}'
  echo '{"on":1,"group":{"a":1}}' > last.json
  expect '{"on":true,"group":{}}' '{"on":true,"group":{}}'
  echo '{"list":[{"n":1}]}' > last.json
  expect '{"list":[{"n":true}]}' '{"list":[{"n":true}]}'
}

@test "a setting that was never declared stays" {
  expect '{"cron":{"jobs":1,"own":2},"_plugins":["x"]}' '{"cron":{"jobs":1,"own":2},"_plugins":["x"]}'
}
