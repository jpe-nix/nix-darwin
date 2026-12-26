# Assert the Studio's static router lane and the fail-closed gate defaults.
{
  pkgs,
  studio,
  userConfig,
}:
let
  inherit (pkgs) lib;
  home = studio.config.home-manager.users.${userConfig.user.name};
  mlx = home.programs.mlx;
  gate = studio.config.programs.llm-gate;
  enabledCatalog = lib.filterAttrs (_: selection: selection.enable) mlx.catalog;
  enabledCatalogKeys = lib.sort builtins.lessThan (lib.attrNames enabledCatalog);
  roleModels = lib.attrValues home.services.aiStack.models;
  qwenId = mlx.roleMap.models.qwen4-35b-a3b-mlx.id;
  mimoId = mlx.roleMap.models.mimo-9b.id;
  ocrId = mlx.roleMap.models.glm-ocr.id;
  args = studio.config.launchd.user.agents.llm-gate.serviceConfig.ProgramArguments;
  findArgValue =
    flag: values:
    if values == [ ] then
      throw "launchd arguments are missing ${flag}"
    else if builtins.head values == flag then
      builtins.elemAt values 1
    else
      findArgValue flag (builtins.tail values);
  caddyfile = findArgValue "--config" args;
  # The same template on loopback ports without TLS, for the live auth probe.
  probeCaddyfile = import ../../modules/darwin/llm-gate-caddyfile.nix {
    inherit pkgs;
    cfg = gate // {
      logDir = ".";
      apiUpstreamPort = 18427;
    };
    apiSiteAddresses = "http://127.0.0.1:18434";
    bindDirective = "";
    tlsDirective = "";
    requestBodyDirective = "";
    clusterSite = "";
  };
  # The Qwen resident runs oMLX under mlx-model-server; MiMo has its own static agent.
  qwenServerArgs = home.launchd.agents.mlx-model-server.config.ProgramArguments;
  mimoServerArgs = home.launchd.agents.mlx-static-resident-mimo-9b.config.ProgramArguments;
  sourceListProbe = studio.extendModules {
    modules = [
      {
        security.pf.allowedTcpServices = [
          {
            port = gate.apiPort;
            sources = [ "127.0.0.1" ];
          }
        ];
      }
    ];
  };
  sourceProbeAnchor = sourceListProbe.config.environment.etc."pf.anchors/nix-hardening".text;
  expectedSourceRule = "pass in quick proto tcp from { 127.0.0.1 } to any port ${toString gate.apiPort} no state";
  pf = studio.config.security.pf;
  servicesOn = port: lib.filter (service: service.port == port) pf.allowedTcpServices;
in
assert
  enabledCatalogKeys == [
    "glm-ocr"
    "mimo-9b"
    "qwen4-35b-a3b-mlx"
  ];
assert lib.all (
  key: enabledCatalog.${key}.class == (if key == "glm-ocr" then "swap" else "resident")
) enabledCatalogKeys;
# The on-demand OCR model shares the Qwen server and unloads when it is idle.
assert mlx.staticResidentContracts.${ocrId}.onDemand;
assert
  toString mlx.staticResidentContracts.${ocrId}.servicePort == findArgValue "--port" qwenServerArgs;
assert
  mlx.omlxModelSettings.models.${mlx.staticResidentContracts.${ocrId}.serverModelName}.ttl_seconds
  > 0;
assert lib.elem qwenId roleModels;
assert lib.elem mimoId roleModels;
assert builtins.all (
  modelId:
  builtins.elem modelId [
    qwenId
    mimoId
    ocrId
  ]
) roleModels;
assert gate.apiPort == 11434;
assert findArgValue "--preflight-model-id" qwenServerArgs == qwenId;
assert findArgValue "--max-concurrent-requests" qwenServerArgs == "4";
assert toString gate.apiUpstreamPort == findArgValue "--port" qwenServerArgs;
assert toString gate.apiUpstreamPort != findArgValue "--port" mimoServerArgs;
assert gate.apiMaxUpstreamConnections == 2;
assert mlx.memoryHardLimitGb == 32;
assert mlx.maxResidentWorkers == 2;
assert mlx.modelConcurrencyLimits.${qwenId} == 4;
assert mlx.modelConcurrencyLimits.${mimoId} == 1;
assert mlx.modelAdmissionLimits.${qwenId} == gate.apiMaxUpstreamConnections;
assert mlx.modelAdmissionLimits.${mimoId} == gate.apiMaxUpstreamConnections;
# Public API passes admit only the SSH sources; router sources come only from
# the private overlay. The cluster pass stays exactly as declared.
assert servicesOn gate.apiPort != [ ];
assert lib.all (service: service.sources == pf.allowedSshSources) (servicesOn gate.apiPort);
assert
  servicesOn gate.clusterPort == [
    {
      sources = pf.allowedSshSources;
      port = gate.clusterPort;
    }
  ];
assert lib.hasInfix expectedSourceRule sourceProbeAnchor;
# A gate that listens on every interface would proxy an unused mirrored port to itself.
assert gate.clusterUpstreamPort != gate.clusterPort;
pkgs.runCommand "check-studio-lane"
  {
    nativeBuildInputs = [
      pkgs.caddy
      pkgs.curl
      pkgs.gnugrep
    ];
    __darwinAllowLocalNetworking = true;
  }
  ''
    grep -Fq 'header Authorization "Bearer {env.LLM_LARGE_BEARER_TOKEN}"' ${caddyfile}
    grep -Fq 'respond @unauthorized 401' ${caddyfile}
    grep -Fq 'reverse_proxy 127.0.0.1:${toString gate.apiUpstreamPort}' ${caddyfile}
    grep -Fq '@other not path /v1/models /v1/chat/completions' ${caddyfile}
    grep -Fq 'respond @other 404' ${caddyfile}
    grep -Fq 'versions 1.1' ${caddyfile}
    grep -Fq 'max_conns_per_host ${toString gate.apiMaxUpstreamConnections}' ${caddyfile}
    grep -FA 4 'reverse_proxy 127.0.0.1:${toString gate.clusterUpstreamPort} {' ${caddyfile} | grep -Fq 'max_conns_per_host 2'
    grep -Fq 'rewrite * /health' ${caddyfile}
    [ "$(grep -Fc 'rewrite * /api/status' ${caddyfile})" = 2 ]

    export HOME=$PWD LLM_LARGE_BEARER_TOKEN=probe
    caddy respond --listen 127.0.0.1:18427 & upstream=$!
    caddy run --adapter caddyfile --config ${probeCaddyfile} & proxy=$!
    trap 'kill $upstream $proxy' EXIT
    expect() {
      want=$1
      shift
      got=$(curl -s -o /dev/null -w '%{http_code}' --path-as-is --retry 20 --retry-delay 1 --retry-connrefused "$@")
      [ "$got" = "$want" ] || { echo "expected $want, got $got: $*"; exit 1; }
    }
    base=http://127.0.0.1:18434
    expect 200 $base/health
    expect 401 -X POST $base/health
    expect 401 $base/health/
    expect 401 $base/health/../v1/models
    expect 200 $base/api/status
    expect 401 -X POST $base/api/status
    expect 401 $base/api/status/
    expect 401 $base/api/status/../../admin
    expect 401 $base/v1/models
    expect 200 -H 'Authorization: Bearer probe' $base/v1/models
    touch $out
  ''
