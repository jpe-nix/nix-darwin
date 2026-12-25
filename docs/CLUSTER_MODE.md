# Two Macs, one model

`mac-cluster` lets both Macs share one large model over a direct Thunderbolt 5 cable, and goes back. It is part of
`nix-ai` (`programs.mlx.clusterMode`) and off by default.

| Command | What it does |
| --- | --- |
| `mac-cluster on` | Checks both Macs, closes the listed apps, activates the profile `cluster` on both, asks the model one question. |
| `mac-cluster off` | Unloads the model, waits until its memory is free, activates the normal profile, on this Mac first. |
| `mac-cluster status` | Shows the mode, free memory on both Macs and tokens per second. |

The profile is a Home Manager `specialisation`. A failed start goes back by itself. Every refusal says its reason.
`--force` goes on anyway and logs that, but never beside a cluster process that still runs.

After a restart in cluster mode, run `mac-cluster off`. A Mac without Home Manager app copies (`targets.darwin.copyApps`)
does that step for itself at boot.

## What this repository adds

- `system.clusterLinkPrep`: link addresses, the Thunderbolt Bridge off, exact sudo rules for the two memory limits, and
  the link `/etc/mac-cluster/home` to the normal Home Manager generation.
- `system.clusterRebuildGate`: `darwin-rebuild` allows a rebuild while the cluster runs, leaving the cluster's own
  parts (link, memory limit, containers, normal user profile) alone. It refuses only when the cluster state is indeterminate
  (a rank without an armed link, or unreadable state).
- `services.clusterMaintenanceWindow`: keeps the maintenance window open while the cluster runs.

## Before the first start

RDMA must be enabled on both Macs: [TB5-RDMA-CLUSTER.md](TB5-RDMA-CLUSTER.md). To check the link:
[FIRST-PLUG-VALIDATION.md](FIRST-PLUG-VALIDATION.md).
