# shellcheck shell=bash
# Point the application firewall at the current Nix store path of each allowed app.
#
# The firewall keys an ad-hoc-signed binary by its signing identifier, which for
# a linker-signed Nix build is the executable name. After a version bump the old
# entry keeps that identifier while its store path is usually garbage-collected,
# and `--add` of the new path does not replace it. So for each allowed Nix store
# path, remove every other Nix store entry with the same executable name.
#
# One `--listapps` read decides what each allowed app needs: missing from the
# list, `--add` then `--unblockapp`; listed but blocked, `--unblockapp` only;
# listed and allowed, no firewall call. A removal can take the permission of its
# executable name with it, so the allowed store path of that name then counts as
# missing. Paths outside the store (uv CPython) follow the same rule without
# stale removal. Every call is idempotent, so running this on each activation is
# safe.
SFW=${ALF_SOCKETFILTERFW:-/usr/libexec/ApplicationFirewall/socketfilterfw}
# The firewall sees the real path of a running program, never a symlink to it.
mapfile -t apps < <(realpath -m -- "$@")
set -- "${apps[@]}"
declare -A allowed=() names=()
for app in "$@"; do
  allowed[$app]=1
  if [[ $app == /nix/store/* ]]; then names[${app##*/}]=1; fi
done
listapps=$("$SFW" --listapps) || true
declare -A state=()
current=""
while IFS= read -r line; do
  # The real tool prints a trailing space after each path; capture the path
  # without it, but keep spaces inside the path.
  if [[ $line =~ ^[0-9]+[[:space:]]*:[[:space:]]*(.*[^[:space:]])[[:space:]]*$ ]]; then
    current=${BASH_REMATCH[1]}
  elif [[ -n $current && $line =~ \((Allow|Block)[[:space:]]+incoming ]]; then
    state[$current]=${BASH_REMATCH[1]}
    current=""
  fi
done <<<"$listapps"
while IFS= read -r line; do
  [[ $line =~ ^[0-9]+[[:space:]]*:[[:space:]]*(/nix/store/[^[:space:]]+) ]] || continue
  listed=${BASH_REMATCH[1]}
  [[ -n ${names[${listed##*/}]:-} && -z ${allowed[$listed]:-} ]] || continue
  # stdout is success noise; stderr stays visible in the activation log.
  if "$SFW" --remove "$listed" >/dev/null; then
    echo "alf-allow-apps: removed stale $listed"
    for app in "$@"; do
      if [[ $app == /nix/store/* && ${app##*/} == "${listed##*/}" ]]; then state[$app]=""; fi
    done
  else
    echo "alf-allow-apps: could not remove stale $listed"
  fi
done <<<"$listapps"
for app in "$@"; do
  case "${state[$app]:-}" in
    Allow) ;;
    Block) "$SFW" --unblockapp "$app" >/dev/null || true ;;
    *)
      "$SFW" --add "$app" >/dev/null || true
      "$SFW" --unblockapp "$app" >/dev/null || true
      ;;
  esac
  echo "alf-allow-apps: allowed $app"
done
