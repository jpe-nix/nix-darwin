# macOS input fragments for standalone Edge GitOps config.
#
# These are interpolated inside the inputs.yml indented string. The splice
# site adds two spaces to its first line, so the remaining lines receive the
# same prefix here.
{ lib }:

let
  indentInputFragment =
    fragment:
    lib.removeSuffix "\n" (
      lib.concatStringsSep "\n" (
        lib.imap0 (i: l: if i == 0 || l == "" then l else "  " + l) (lib.splitString "\n" fragment)
      )
    );

  unifiedLogsRaw = ''
    # Unified Logging Subsystem, native Source.
    #
    # readMode is DELIBERATELY ABSENT. "lastEntry" is not a valid enum
    # value (the validator accepts oldest|newest only), so Cribl
    # rejected this whole input with CrudEntityInvalidError on every
    # restart -- it had never once initialized. Do not re-add it; the
    # default ("from last entry") is what was wanted anyway.
    #
    # Crash, jetsam, memory pressure, GPU and thermal events are absent here:
    # a pack's own Source collects them.
    in_macos_unified_logs:
      type: apple_unified_logs
      disabled: false
      # interval 60: measured fewer poll overruns than the default; poll windows stay a few seconds.
      interval: 60
      #
      # WindowServer/SkyLight freeze & responsiveness anomalies:
      # "synchronize timed out" and WindowServer "failed to act" or
      # "Clearing datagram buffer" (replacing
      # broad log-store scans with a lightweight stall loop).
      # sudo authentication: each PAM module's verdict, the Touch ID
      # (LocalAuthentication) result, and the password fallback; plus
      # kernel library-validation rejections of third-party PAM
      # modules. Measured over 2 h: 2,031 events, 1,968 of them
      # library-validation rejections.
      # launchd and loginwindow clauses are narrow by design: launchd is limited to
      # spawn, exit, throttle and crash phrases, all kept by the unified-log pack's
      # drop filter (spawn plus exit lines measured ~1.4/s); loginwindow to timeout
      # and hang phrases. Volume not measured.
      # eslogger's own events are excluded here; in_macos_eslogger collects them.
      # Time Machine: every event in subsystem com.apple.TimeMachine, plus the
      # timemachine-backup: lines the schedule guard writes through logger.
      # Ports: a device that connects or disconnects, the link state of network
      # interfaces, and the kernel's Thunderbolt and USB messages.
      predicate: >-
        process != "eslogger" AND (eventMessage CONTAINS[c] "synchronize timed out" OR
        (process == "WindowServer" AND (eventMessage CONTAINS[c] "failed to act" OR eventMessage CONTAINS[c] "Clearing datagram buffer")) OR
        (process == "sudo" AND (eventMessage CONTAINS "pam_sm_authenticate" OR eventMessage CONTAINS "evaluatePolicy on" OR eventMessage CONTAINS "Authorization result" OR eventMessage CONTAINS "Error obtaining the authtok")) OR
        (process == "kernel" AND eventMessage CONTAINS "Library Validation failed") OR
        ((process == "WindowServer" OR process == "SkyLight") AND (eventMessage CONTAINS[c] "synchronize timed out" OR eventMessage CONTAINS[c] "failed to act" OR eventMessage CONTAINS[c] "hang" OR eventMessage CONTAINS[c] "watchdog")) OR
        process == "watchdogd" OR
        (process == "runningboardd" AND (eventMessage CONTAINS[c] "timed out" OR eventMessage CONTAINS[c] "timeout")) OR
        process == "spindump" OR process == "hangtracerd" OR
        (process == "kernel" AND eventMessage CONTAINS[c] "apfs" AND (eventMessage CONTAINS[c] "slow" OR eventMessage CONTAINS[c] "stall" OR eventMessage CONTAINS[c] "timeout" OR eventMessage CONTAINS[c] "took")) OR
        (process == "tccd" AND (eventMessage CONTAINS[c] "timed out" OR eventMessage CONTAINS[c] "timeout")) OR
        (process == "launchd" AND (eventMessage CONTAINS[c] "Successfully spawned" OR eventMessage CONTAINS[c] "spawn deferred" OR eventMessage CONTAINS[c] "internal event: EXITED" OR eventMessage CONTAINS[c] "ran for" OR eventMessage CONTAINS[c] "exited due to" OR eventMessage CONTAINS[c] "did not exit" OR eventMessage CONTAINS[c] "throttl" OR eventMessage CONTAINS[c] "crash")) OR
        (process == "loginwindow" AND (eventMessage CONTAINS[c] "timed out" OR eventMessage CONTAINS[c] "timeout" OR eventMessage CONTAINS[c] "hang" OR eventMessage CONTAINS[c] "watchdog")) OR
        subsystem == "com.apple.TimeMachine" OR
        (process == "logger" AND eventMessage BEGINSWITH "timemachine-backup: ") OR
        (process == "accessoryd" AND eventMessage CONTAINS "SERVICE") OR
        (process == "configd" AND (eventMessage CONTAINS "link status" OR eventMessage CONTAINS "interface detaching")) OR
        (process == "kernel" AND (sender CONTAINS "Thunderbolt" OR sender CONTAINS "IOPort" OR sender CONTAINS "USB")))
      sendToRoutes: false
      connections:
        - pipeline: macos_unified_logs
          output: cribl_stream
  '';

  # eslogger's own output (modules/darwin/eslogger.nix). The subsystem and
  # category are the defaults `eslogger --help` names for --oslog.
  esloggerRaw = ''
    in_macos_eslogger:
      type: apple_unified_logs
      disabled: false
      interval: 60
      predicate: 'process == "eslogger" AND subsystem == "com.apple.eslogger" AND category == "events"'
      sendToRoutes: false
      connections:
        - pipeline: macos_process_lifecycle
          output: cribl_stream
  '';

  # Application firewall, its network extension and the packet filter.
  firewallRaw = ''
    in_firewall_logs:
      type: apple_unified_logs
      disabled: false
      interval: 60
      predicate: >-
        process == "socketfilterfw" OR subsystem == "com.apple.alf" OR subsystem == "com.apple.pf" OR
        (subsystem == "com.apple.networkextension" AND category CONTAINS[c] "firewall")
      sendToRoutes: false
      connections:
        - pipeline: firewall_logs
          output: cribl_stream
  '';
in
{
  unifiedLogs = indentInputFragment unifiedLogsRaw;
  eslogger = indentInputFragment esloggerRaw;
  firewall = indentInputFragment firewallRaw;
}
