{ lib, hostConfig, ... }:
let
  workstation = hostConfig.homebrew.enableWorkstationApps;
in
{
  # A restart for an update stops at the FileVault login, so macOS updates wait for a person.
  system.defaults.SoftwareUpdate.AutomaticallyInstallMacOSUpdates = false;

  # Keyed by absolute path: a bare domain is written as root into /var/root, not system-wide.
  # macOS performs the App Store updates itself; these are its native preferences.
  system.defaults.CustomSystemPreferences = lib.mkIf workstation {
    "/Library/Preferences/com.apple.commerce".AutoUpdate = true;
    "/Library/Preferences/com.apple.SoftwareUpdate" = {
      AutomaticCheckEnabled = true;
      AutomaticDownload = true;
      AutomaticallyInstallAppUpdates = true;
    };
  };
}
