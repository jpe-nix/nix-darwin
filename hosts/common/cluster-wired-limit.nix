# Hands the memory limits of system.clusterLinkPrep to `mac-cluster`, so the values it sets are the ones sudo allows.
{
  lib,
  osConfig,
  hostConfig,
  ...
}:
let
  linkPrep = osConfig.system.clusterLinkPrep;
in
{
  programs.mlx.clusterMode = lib.mkIf (hostConfig.mlx.clusterMode.enable or false) {
    wiredLimitMb = linkPrep.clusterWiredLimitMb;
    inherit (linkPrep) standaloneWiredLimitMb;
  };
}
