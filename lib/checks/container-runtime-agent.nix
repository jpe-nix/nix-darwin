# The container runtime agent. Its file sits in /Library/LaunchAgents with the Background
# session type, so launchd loads it for every account on the Mac, system accounts included.
# Two properties keep that harmless: the program leaves with status 0 for an account that is
# not the runtime's own user, and the log pair it opens lives in the machine-wide log folder.
{ pkgs, configs }:
let
  inherit (pkgs) lib;

  # The upstream module interpolates its sync script into the activation text, and that
  # script is the only rendered place naming the agent's plist. Reading the text (never the
  # system derivation) keeps this check to three small store paths.
  activationTextOf =
    cfg:
    lib.concatStringsSep "\n" (lib.mapAttrsToList (_: entry: entry.text) cfg.system.activationScripts);

  hostCheck =
    hostName: darwinConfig:
    let
      activationText = pkgs.writeText "container-activation-${hostName}.txt" (
        activationTextOf darwinConfig.config
      );
    in
    pkgs.runCommand "check-container-runtime-agent-${hostName}" { } ''
      set -e
      fail() { echo "container-runtime-agent ${hostName}: $1" >&2; exit 1; }

      sync=$(grep -oE '/nix/store/[0-9a-z]+-sync-container-launchd-files' '${activationText}' | head -n 1)
      [ -n "$sync" ] || fail "activation text names no sync-container-launchd-files script"
      sync_bin="$sync/bin/sync-container-launchd-files"
      [ -f "$sync_bin" ] || fail "no $sync_bin"

      plist=$(grep -oE '/nix/store/[^" ]+\.runtime\.plist' "$sync_bin" | head -n 1)
      [ -n "$plist" ] || fail "sync script names no .runtime.plist"
      [ -f "$plist" ] || fail "no $plist"

      # toPlist puts every key on its own line; flattening lets one sed span a key and value.
      flat=$(tr -d ' \n\t' < "$plist")
      value_of() {
        printf '%s' "$flat" | sed -n "s:.*<key>$1</key><array><string>\([^<]*\)<.*:\1:p"
      }
      plain_value_of() {
        printf '%s' "$flat" | sed -n "s:.*<key>$1</key><string>\([^<]*\)<.*:\1:p"
      }

      stdout_path=$(plain_value_of StandardOutPath)
      stderr_path=$(plain_value_of StandardErrorPath)
      case "$stdout_path" in
        /Library/Logs/*) ;;
        *) fail "StandardOutPath is '$stdout_path', expected the machine-wide /Library/Logs";;
      esac
      case "$stderr_path" in
        /Library/Logs/*) ;;
        *) fail "StandardErrorPath is '$stderr_path', expected the machine-wide /Library/Logs";;
      esac

      # Background, not Aqua: Aqua would hide the runtime from SSH sessions.
      session_type=$(value_of LimitLoadToSessionType)
      [ "$session_type" = Background ] || fail "LimitLoadToSessionType is '$session_type', expected Background"

      program=$(value_of ProgramArguments)
      [ -n "$program" ] || fail "ProgramArguments names no program"
      [ -f "$program" ] || fail "no $program"
      # The first command in the program must be the guard, so an account that is neither
      # root nor the runtime's own user leaves 0 before running any container command.
      first_command=$(grep -vE '^[[:space:]]*(#.*)?$' "$program" | head -n 1)
      case "$first_command" in
        *'id -u'*'exit 0'*) ;;
        *) fail "program $program starts with '$first_command', expected the other-account guard";;
      esac

      touch "$out"
    '';
in
pkgs.runCommand "check-container-runtime-agent" { } ''
  ${lib.concatMapStringsSep "\n" (check: "test -e ${check}") (
    lib.attrValues (lib.mapAttrs hostCheck configs)
  )}
  touch $out
''
