{
  pkgs,
  configs,
  userConfig,
}:

let
  inherit (pkgs) lib;
  configWithQuota = configs.default.extendModules {
    modules = [
      ({ lib, ... }: {
        home-manager.users.${userConfig.user.name}.services.aiStack.agentQuotaQueryUrl =
          lib.mkForce "https://quota.invalid";
      })
    ];
  };
  edgeFiles = configWithQuota.config.programs.cribl-edge.standalone.configFiles;
  sanitize =
    text:
    builtins.replaceStrings
      [ userConfig.user.homeDir userConfig.user.name userConfig.logging.syslog.server ]
      [ "/Users/fixture-user" "fixture-user" "stream.invalid" ]
      text;
  inputsText = sanitize edgeFiles."inputs.yml";
  outputsText = sanitize edgeFiles."outputs.yml";
  inputsFile = pkgs.writeText "cribl-inputs.yml" inputsText;
  outputsFile = pkgs.writeText "cribl-outputs.yml" outputsText;
in
assert lib.hasInfix "in_codex_sessions_" inputsText;
assert lib.hasInfix "codex_quota_metrics" inputsText;
assert lib.hasInfix "cribl_agent_quota_metrics" outputsText;
assert lib.hasInfix "https://quota.invalid/api/v1/write" outputsText;
pkgs.runCommand "check-cribl-edge-yaml"
  {
    nativeBuildInputs = [
      pkgs.jq
      pkgs.yq-go
    ];
  }
  ''
    yq -o=json '.' ${inputsFile} > inputs.json
    yq -o=json '.' ${outputsFile} > outputs.json

    jq -e '(.inputs | type == "object")' inputs.json > /dev/null
    jq -e '(.outputs | type == "object")' outputs.json > /dev/null

    input_key_count=$(grep -Ec '^  in_[A-Za-z0-9_-]+:$' ${inputsFile})
    parsed_input_count=$(jq '.inputs | length' inputs.json)
    test "$input_key_count" -eq "$parsed_input_count"

    output_names=$(jq -c '.outputs | keys' outputs.json)
    jq -e --argjson outputs "$output_names" '
      [.inputs[] | (.connections // [])[]] as $connections
      | all($connections[];
          has("output")
          and (.output as $output | ($outputs | index($output)) != null))
    ' inputs.json > /dev/null

    jq -e '
      [.inputs[] | select(.type == "file") | .filenames[]?] as $patterns
      | all($patterns[];
          if type == "string" then startswith("*") or startswith("!*") else false end)
    ' inputs.json > /dev/null

    # Edge ignores `recurse` on a file input and walks the whole tree; `depth` is the setting.
    jq -e 'all(.inputs[] | select(.type == "file"); has("recurse") | not)' inputs.json > /dev/null

    touch "$out"
  ''
