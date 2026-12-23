#!/usr/bin/env bash
# cribl-edge-prune-packs.sh - Remove Cribl Edge packs that are no longer declared
#
# Only touches pack directories that hold the .nix-store-path marker written by
# cribl-edge-deploy-pack.sh, so Cribl's own directories (cribl, edge, ui) and
# packs installed by hand stay.
#
# Arguments:
#   $1  - Cribl data dir (e.g., "/opt/cribl-data")
#   $2+ - Declared pack names

DATA_DIR="${1:?data dir required}"
shift
REGISTRY="$DATA_DIR/package.json"

for marker in "$DATA_DIR"/default/*/.nix-store-path; do
  [ -f "$marker" ] || continue
  pack_dir="${marker%/.nix-store-path}"
  name="${pack_dir##*/}"
  for declared in "$@"; do
    [ "$name" = "$declared" ] && continue 2
  done

  if [ -f "$REGISTRY" ]; then
    # Written in place, which keeps the file's owner and mode.
    updated=$(jq --arg n "$name" 'del(.dependencies[$n]?)' "$REGISTRY")
    printf '%s\n' "$updated" > "$REGISTRY"
  fi
  rm -rf "$pack_dir"
  echo "[cribl-edge-prune-packs] removed $name"
done
