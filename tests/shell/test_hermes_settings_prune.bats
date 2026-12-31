#!/usr/bin/env bats
# A setting that Nix stops declaring leaves Hermes's config.yaml; what Hermes or a person wrote stays.

@test "only settings Nix wrote and no longer declares are deleted" {
  cd "$BATS_TEST_TMPDIR"
  echo '{"model":{"default":"a"},"cron":{"model":"b","jobs":1},"delegation":{"model":"c"},"agent":{"effort":"low"}}' > first.json
  echo '{"model":{"default":"a"},"cron":{"jobs":1}}' > second.json
  # Hermes added _plugins and delegation.depth, and changed agent.effort.
  cat > config.yaml << 'YAML'
model: {default: a}
cron: {model: b, jobs: 1}
delegation: {model: c, depth: 2}
agent: {effort: high}
_plugins: [x]
YAML
  prune() { python3 "$BATS_TEST_DIRNAME/../../hosts/common/scripts/hermes-settings-prune.py" "$1" last.json config.yaml; }

  prune first.json
  [ "$(yq -o=json -I=0 '.cron' config.yaml)" = '{"model":"b","jobs":1}' ]

  prune second.json
  [ "$(yq -o=json -I=0 '.' config.yaml)" = '{"model":{"default":"a"},"cron":{"jobs":1},"delegation":{"depth":2},"agent":{"effort":"high"},"_plugins":["x"]}' ]
  cmp <(jq -S . second.json) <(jq -S . last.json)
}
