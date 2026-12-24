# macOS local log configuration
#
# /etc/syslog.conf holds the stock local rules only. Mac telemetry, the
# firewall events included, ships through the local Cribl Edge
# (hosts/common/cribl.nix): BSD syslogd sends RFC3164, which carries no year
# and no timezone, and this Mac stays on local time.
#
# Raw pf packet logging (pflog0) is NOT captured: macOS ships no pflogd and
# the default pf ruleset has no `log` rules.

{ lib, ... }:

let
  userConfig = import ../../lib/user-config.nix;
in
{
  # Auto-rename syslog.conf if it has unrecognized content (runs before etc check)
  # This prevents "Unexpected files in /etc" errors during darwin-rebuild
  # See: https://github.com/nix-darwin/nix-darwin/issues/149
  system.activationScripts.preActivation.text = lib.mkBefore ''
    if [[ -f /etc/syslog.conf ]] && [[ ! -L /etc/syslog.conf ]]; then
      # File exists and is not a symlink - check if it's nix-managed
      if ! grep -q "Managed by nix-darwin" /etc/syslog.conf 2>/dev/null; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] [INFO] Backing up /etc/syslog.conf to /etc/syslog.conf.before-nix-darwin"
        /bin/mv /etc/syslog.conf /etc/syslog.conf.before-nix-darwin
      fi
    fi
  '';

  environment.etc = {
    # Stock local rules only — no remote forwarding (see header).
    "syslog.conf".text = ''
      # macOS Syslog Configuration
      # Managed by nix-darwin - do not edit manually
      #
      # Local logging only. Remote shipping is handled by Cribl Edge
      # (hosts/common/cribl.nix), never by syslogd remote rules.

      *.notice;authpriv,remoteauth,ftp,install,internal.none	/var/log/system.log
      auth,authpriv.*;remoteauth.crit			/var/log/system.log
      mail.*						/var/log/mail.log
      install.*					/var/log/install.log
    '';

    # Tailed by Cribl Edge: offbox-sync job facts (in_offload_facts) and
    # generic user launchd job logs (in_local_jobs). Rotated by the system
    # newsyslog run. Flags: G glob, J bzip2, B no rotation banner injected into
    # files Cribl Edge tails, N no syslogd signal.
    "newsyslog.d/workstation-jobs.conf".text = ''
      # logfilename [owner:group] mode count size when flags
      ${userConfig.user.homeDir}/Library/Logs/offbox-sync/*.log ${userConfig.user.name}:staff 640 3 10240 * BGJN
      ${userConfig.user.homeDir}/Library/Logs/offbox-sync/offload.jsonl ${userConfig.user.name}:staff 640 3 1024 * BJN
      ${userConfig.user.homeDir}/Library/Logs/local-jobs/*.log ${userConfig.user.name}:staff 640 3 10240 * BGJN
    '';
  };

  # HUP syslogd: environment.etc swaps the symlink but never signals the
  # daemon, so without this the previous /etc/syslog.conf (including the
  # retired remote-forward rule) keeps running from memory until reboot.
  system.activationScripts.postActivation.text = lib.mkAfter ''
    /usr/bin/pkill -HUP syslogd 2>/dev/null || true
  '';
}
