{
  programs.agentSkills = {
    # Codex scans both native roots. Select ~/.agents/skills for the shared
    # catalog; never also link ~/.codex/skills, which scans every skill twice.
    root = "agents";

    # The groups that sessions open in every kind of repository. Codex, Cursor,
    # OpenCode, qwen and Antigravity list this whole tree at each start.
    activeGroups = [
      "core"
      "agentops-core"
      "git"
      "review"
      "session"
    ];

    # Domain groups follow the repository's owner, so a new repository needs no
    # declaration. AGENTS.md `skill-groups:` adds to these for one repository.
    originGroups = {
      "^jpe-(ansible|opentofu)/" = [ "homelab" ];
      "^jpe-siem-observability/" = [
        "homelab"
        "observability"
      ];
      "^jpe-splunk/" = [ "splunk" ];
      "^jpe-nix/" = [ "nix" ];
      "^(jacobpevans-ai|jpe-ai-agents|jpe-claude)/" = [ "authoring" ];
    };
  };
}
