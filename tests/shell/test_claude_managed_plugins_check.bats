#!/usr/bin/env bats

setup() {
  installed_settings="$BATS_TEST_TMPDIR/managed-settings.json"
  cp "$CLAUDE_MANAGED_SETTINGS_EXPECTED" "$installed_settings"

  clean_root="$BATS_TEST_TMPDIR/clean"
  disabling_root="$BATS_TEST_TMPDIR/disabling"
  mkdir -p "$clean_root/.claude" "$disabling_root/.claude"

  printf '%s\n' '{"enabledPlugins":{"some-other-plugin@marketplace":false}}' \
    > "$clean_root/.claude/settings.json"
  printf '%s\n' '{"enabledPlugins":{"jpe-ai-delegation@jacobpevans-cc-plugins":false}}' \
    > "$disabling_root/.claude/settings.local.json"
}

@test "fails when project settings disable a managed plugin" {
  run "$CLAUDE_MANAGED_PLUGINS_CHECK" \
    --settings-file "$installed_settings" \
    --workspace-root "$disabling_root"

  [ "$status" -ne 0 ]
  [[ "$output" == *"disables managed plugin jpe-ai-delegation@jacobpevans-cc-plugins"* ]]
}

@test "succeeds when managed settings match and project settings are clean" {
  run "$CLAUDE_MANAGED_PLUGINS_CHECK" \
    --settings-file "$installed_settings" \
    --workspace-root "$clean_root"

  [ "$status" -eq 0 ]
  [[ "$output" == *"managed settings match"* ]]
}

@test "fails when the installed managed settings file is missing or differs" {
  rm "$installed_settings"
  run "$CLAUDE_MANAGED_PLUGINS_CHECK" --settings-file "$installed_settings"

  [ "$status" -ne 0 ]
  [[ "$output" == *"managed settings file is missing"* ]]

  printf '%s\n' '{}' > "$installed_settings"
  run "$CLAUDE_MANAGED_PLUGINS_CHECK" --settings-file "$installed_settings"

  [ "$status" -ne 0 ]
  [[ "$output" == *"differs from the rendered configuration"* ]]
}
