# Released Cribl Edge pack pins for the macOS Edge (standalone GitOps config).
#
# Each pack is a fetchzip of its released .crbl (tar.gz) asset, pinned by the
# SRI hash of the unpacked tree. ./cribl.nix consumes this attrset three ways:
# `packs` (deployment, gated by the homelab-contracts catalog), worker-level
# pipelines and breakers, and exec command text. The pins hold no Cribl content;
# that lives in the pack repositories.
{ pkgs }:

{
  cc-edge-codex-io = pkgs.fetchzip {
    url = "https://github.com/jpe-cribl/cc-edge-codex-io/releases/download/v0.1.7/cc-edge-codex-io-v0.1.7.crbl";
    extension = "tar.gz";
    hash = "sha256-rq3uHITEcBoVy62dVs5+SKT51ANcGeUXMbBycnVyiaE=";
    stripRoot = false;
  };
  cc-edge-gemini-antigravity-io = pkgs.fetchzip {
    url = "https://github.com/JacobPEvans-personal/cc-edge-gemini-antigravity-io/releases/download/v0.4.1/cc-edge-gemini-antigravity-io-v0.4.1.crbl";
    extension = "tar.gz";
    hash = "sha256-VzRPBode10yLdDqmcaOhwWnTpUVmF10OwVkXZtyjGJ4=";
    stripRoot = false;
  };
  cc-edge-macos-diagnostic-reports-io = pkgs.fetchzip {
    url = "https://github.com/jpe-cribl/cc-edge-macos-diagnostic-reports-io/releases/download/v0.1.0/cc-edge-macos-diagnostic-reports-io-0.1.0.crbl";
    extension = "tar.gz";
    hash = "sha256-M9zG4nzb/hR+qZsn20OI6mBuEs7Ms94DvuU/riL7ftQ=";
    stripRoot = false;
  };
  cc-edge-macos-power-thermal-io = pkgs.fetchzip {
    url = "https://github.com/jpe-cribl/cc-edge-macos-power-thermal-io/releases/download/v0.2.0/cc-edge-macos-power-thermal-io-0.2.0.crbl";
    extension = "tar.gz";
    hash = "sha256-kj3EBCdIcjTmsNwuJpzOwzP0QpjGgVR0rf4BfCrORAk=";
    stripRoot = false;
  };
  cc-edge-ai-transcript-shared-io = pkgs.fetchzip {
    url = "https://github.com/jpe-cribl/cc-edge-ai-transcript-shared-io/releases/download/v0.2.1/cc-edge-ai-transcript-shared-io-v0.2.1.crbl";
    extension = "tar.gz";
    hash = "sha256-9aTSOA58B1Ehd+8foali7jtr+OOyp2vmy8gFBL9Q/I4=";
    stripRoot = false;
  };
  cc-edge-mlx-serving-io = pkgs.fetchzip {
    url = "https://github.com/jpe-cribl/cc-edge-mlx-serving-io/releases/download/v0.1.0/cc-edge-mlx-serving-io-0.1.0.crbl";
    extension = "tar.gz";
    hash = "sha256-lzI55b197G3VbkCB5Kdlxwol5QeuMT7ZF1nWFB0PUw0=";
    stripRoot = false;
  };
  cc-edge-macos-process-telemetry-io = pkgs.fetchzip {
    url = "https://github.com/jpe-cribl/cc-edge-macos-process-telemetry-io/releases/download/v0.1.1/cc-edge-macos-process-telemetry-io-0.1.1.crbl";
    extension = "tar.gz";
    hash = "sha256-9Yc1FklTOW7W901RqAozoTpqdO5sqIRBbsgC7bhzNhk=";
    stripRoot = false;
  };
  cc-edge-macos-firewall-io = pkgs.fetchzip {
    url = "https://github.com/jpe-cribl/cc-edge-macos-firewall-io/releases/download/v0.1.0/cc-edge-macos-firewall-io-0.1.0.crbl";
    extension = "tar.gz";
    hash = "sha256-vFA884aCw3k4osT494vSsd87ykw95nt16195YTr8g4s=";
    stripRoot = false;
  };
  cc-edge-macos-unified-logs-io = pkgs.fetchzip {
    url = "https://github.com/jpe-cribl/cc-edge-macos-unified-logs-io/releases/download/v0.1.0/cc-edge-macos-unified-logs-io-0.1.0.crbl";
    extension = "tar.gz";
    hash = "sha256-b08dmz2s1c7Sz56RGb9Pj1LFlgHU6BOi5deLNaqk4jc=";
    stripRoot = false;
  };
}
