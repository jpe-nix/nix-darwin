# macmon Prometheus exporter: GPU active residency and power metrics on
# /metrics, scraped by the homelab Prometheus for accelerator busy %.
{
  lib,
  config,
  launchdTrampolineArgs,
  pkgs,
  ...
}:
{
  options.services.macmon-exporter.port = lib.mkOption {
    type = lib.types.port;
    default = 9090;
    description = "TCP port the macmon exporter serves /metrics on.";
  };

  config.launchd.daemons.macmon-exporter.serviceConfig = {
    Label = "dev.local.macmon-exporter";
    # The store path changes with each macmon version, so activation reloads the
    # daemon onto the installed binary.
    ProgramArguments = launchdTrampolineArgs "macmon-exporter" [
      (lib.getExe pkgs.macmon)
      "serve"
      "--port"
      (toString config.services.macmon-exporter.port)
    ];
    RunAtLoad = true;
    KeepAlive = true;
    ThrottleInterval = 30;
    StandardOutPath = "/var/log/macmon-exporter.log";
    StandardErrorPath = "/var/log/macmon-exporter.log";
  };
}
