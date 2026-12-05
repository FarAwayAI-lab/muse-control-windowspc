# personal-ai-desktop-hand

Give a personal AI agent a secure "hand" on the user's Windows PC:
Tailscale/SSH reachability plus a localhost-only, token-authenticated,
whitelist-limited desktop service (compressed screenshots, UIA
click-by-name, batched actions, visible on-screen indicator) so the AI
can see the desktop and operate GUIs — not just run shell commands.

- **Skill playbook**: [SKILL.md](SKILL.md)
- **功能介绍（中文）**: [功能介绍.md](功能介绍.md)
- **Deep dives**: [connection](references/connection.md) ·
  [security design](references/security.md) ·
  [operations lessons](references/operations.md)
- **Code**: `scripts/` — server, indicator, installer, self-test
  (PowerShell, runs on the PC) and the agent-side Python client.

Agent-agnostic by design: any personal AI that can hold an SSH tunnel
can drive the hand. Born from a production setup, with the security
model hardened through two justified refusals by the coding agent
asked to build weaker variants.
