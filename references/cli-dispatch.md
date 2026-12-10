# CLI dispatch strategy on the user's PC

The personal AI is the secretary: memory, dispatch, verification,
preliminary acceptance. Specialist CLIs on the PC are employees.
Route by task type, not by habit:

| Worker | Use for | Invocation notes |
|---|---|---|
| Codex CLI | Long autonomous coding, large refactors, sandboxed test iteration; image generation via its image tool | Brief as a FILE, never a long command-line argument (cmd.exe mangles it). Launch via scheduled task `/IT` in the interactive session; session-0 SSH launches hang silently. Needs explicit proxy env if the PC uses a local proxy. Model: stronger/faster tier for operating the computer, coding tier for build tasks. |
| Gemini desktop client (Neon, max thinking) | Deep-thinking consultation, L2 creation, L3 key judgment | GUI only, occupies the desktop; schedule around the user and yield immediately when a human uses the PC. Image gen must go through the client's image entry point, not plain chat. Video quota is a compute pool refreshing every few hours, not unlimited. |
| Antigravity CLI (agy) | Gemini-pool headless prompts | Credential is bound to the interactive session; run via scheduled task `/IT`, never from SSH session 0. |
| Claude (local) | Only with the user's explicit approval each time | Approval for one task does not carry to the next; sub-agents' plans involving Claude need the user's own sign-off. |
| Local GPU (ComfyUI etc.) | Non-face video shots, batch stills when quota-bound | Check VRAM/RAM and queue before starting; size to the card; after finishing verify resources released and delete one-time launcher tasks immediately. A cancelled job must be verified dead at queue/process level. |

Rules:
- One heavy job at a time on the PC; check for running jobs first.
- The secretary writes the brief, reviews output, and does preliminary
  acceptance with a written checklist; the user is final judge.
- Thinking-heavy decisions go to the strongest available model first
  (e.g. Neon max thinking) before execution, especially when the
  agent's own reasoning depth is reduced.
- Never route the user's replies through a weaker model for speed.
- Yield the desktop to humans instantly; save progress and report.
