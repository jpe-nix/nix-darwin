{
  programs.agentSkills = {
    # Codex scans both native roots. Select ~/.agents/skills for the shared
    # catalog; never also link ~/.codex/skills, which scans every skill twice.
    root = "agents";

    # The groups that sessions open in every kind of repository. Codex, Cursor,
    # OpenCode, qwen and Antigravity list this whole tree at each start.
    # The private host maps domain groups to repositories with `originGroups`.
    activeGroups = [
      "core"
      "agentops-core"
      "git"
      "review"
      "session"
    ];
  };
}
