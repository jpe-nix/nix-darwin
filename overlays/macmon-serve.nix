# macmon with the `serve` Prometheus exporter, outside the store's hard links
#
# `macmon serve` (HTTP /metrics) first shipped in v0.9.0; the pinned nixpkgs
# still carries an older release without it. The homelab scrapes it for Mac
# GPU busy %.
#
# TEMPORARY: remove version, src, cargoDeps and checkFlags when the pinned
# nixpkgs carries macmon >= 0.9.0.
#
# The Nix store optimiser hard-links identical files into /nix/store/.links,
# except below *.app/Contents on macOS. The application firewall identifies a
# program by its path and searches all of its hard links, so macmon lives in
# such a directory. Contents/Helpers holds plain executables; Contents/MacOS
# would make codesign expect a complete app bundle.

final: prev:
prev.lib.optionalAttrs prev.stdenv.isDarwin {
  macmon = prev.macmon.overrideAttrs (
    finalAttrs: _: {
      # renovate: datasource=github-releases depName=vladkens/macmon
      version = "0.12.3";
      src = final.fetchFromGitHub {
        owner = "vladkens";
        repo = "macmon";
        tag = "v${finalAttrs.version}";
        hash = "sha256-4Q+vabXL5wGezrM+APA2VtcGD+Yr9RyQOOv6Pt9NhA0=";
      };
      cargoDeps = final.rustPlatform.fetchCargoVendor {
        inherit (finalAttrs) src;
        hash = "sha256-f30Q02d+EWJhuHlPV3SBtx8b8WLdlpOIo9jPOJw0kZI=";
      };
      # The build sandbox cannot see launchd (pid 1), which these tests sample.
      checkFlags = [
        "--skip=procs::tests::samples_current_process"
        "--skip=procs::tests::ps_rows_are_reused_until_the_next_run"
      ];
      postFixup = ''
        helpers=$out/libexec/macmon.app/Contents/Helpers
        mkdir -p "$helpers"
        mv "$out/bin/macmon" "$helpers/macmon"
        ln -s "$helpers/macmon" "$out/bin/macmon"
      '';
    }
  );
}
