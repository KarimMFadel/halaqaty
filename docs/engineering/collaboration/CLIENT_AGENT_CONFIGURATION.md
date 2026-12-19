# Client agent configuration

Halaqaty keeps shared role briefs in `.github/agents/*.agent.md`. Client-specific profiles adapt those briefs to each client's format; they are not separate policy authorities:

- GitHub Copilot: `.github/agents/*.agent.md` contains the shared role briefs and Copilot metadata.
- OpenCode: `.opencode/agents/*.md` contains thin client adapters to the shared role briefs.
- Codex: `.codex/agents/*.toml` contains thin client adapters to the shared role briefs.
- Claude: `CLAUDE.md` imports `AGENTS.md` and points to the shared role briefs.

Spec-Kit workflow agents remain in their existing client-specific directories and continue to own the feature lifecycle. The role agents provide focused domain advice and implementation within approved scope. Client metadata and tool controls are intentionally platform-specific; compare role prompt content and governing instructions when reviewing changes. No generator or universal canonical agent format is assumed.

Use only the smallest relevant set of roles under the workflow harness. Tech Lead is a read-only reviewer. Parent-session permissions still govern execution.

Project quality skills remain in .github/skills/ for Copilot and .opencode/skills/ for OpenCode. Other clients should follow the harness fallback: read the relevant project SKILL.md and apply it manually unless that client exposes the skill as callable. Do not add duplicate .agents/skills/ wrappers while OpenCode also discovers that shared directory; duplicate skill names can conflict.

Third-party skill repositories are discovery sources, not trusted project requirements. Review source, license, dependencies, tool access, and Halaqaty fit before importing; do not add a mandatory scanner or CI gate without evidence.

## Validation

When client releases are available, check each client's own schema and profile discovery behavior. A file-format check alone does not prove runtime discovery. For Codex, custom project profiles are standalone TOML files; project `AGENTS.md` remains an instruction file, not an agent profile.
