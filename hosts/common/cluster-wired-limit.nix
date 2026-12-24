# Hands the memory limits of system.clusterLinkPrep to `mac-cluster`, so the values it sets are the ones sudo allows.
{ osConfig, ... }:
{
  programs.mlx.clusterMode = {
    wiredLimitMb = osConfig.system.clusterLinkPrep.clusterWiredLimitMb;
    inherit (osConfig.system.clusterLinkPrep) standaloneWiredLimitMb;
  };
}
