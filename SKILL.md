---
name: personal-ai-desktop-hand
description: Give a personal AI agent a secure "hand" on the user's Windows PC — reach the PC over Tailscale/SSH, then see the desktop and act on it (compressed screenshots, UIA element tree with click-by-name, batched mouse/keyboard/launch actions) through a localhost-only, token-authenticated, whitelist-limited resident service with a visible on-screen indicator.
---

# Personal AI Desktop Hand — secure desktop control for a personal AI

Use this skill when the user wants their AI assistant to actually operate
their Windows PC: open apps, click through GUIs, type, read screens — the
things a plain SSH shell cannot do. The design is deliberately
agent-agnostic: the "hand" is a small local service with an HTTP API; any
personal AI that can hold an SSH tunnel can drive it.

## Why SSH alone is not enough

An SSH login lands in a non-interactive session (session 0). The user's
desktop — their windows, their apps, their mouse — lives in a separate
interactive session. SSH gives you a shell, never the desktop. The hand
therefore runs **inside the user's interactive session** (started at logon
by a scheduled task) and exposes a narrow, authenticated API that the
agent reaches through an SSH tunnel. See `references/connection.md`.

## Architecture

```
AI agent ──SSH tunnel (-L)──► 127.0.0.1:8765 on the PC
                                   │
                    server.ps1 (interactive session, at logon)
                    ├─ GET  /ping   (no auth)
                    ├─ GET  /shot   (token)  compressed screenshot
                    ├─ POST /act    (token)  batched actions, loud errors
                    └─ POST /uia    (token)  UI Automation element tree
                    indicator.ps1: always-on-top status window
                    with Start/Stop buttons the user can hit any time
```

## Security model (non-negotiable)

This is a remote-control channel into someone's PC; the secure shape is
the point of this skill. Do not deploy a weaker variant. Details and the
reasoning — including why an autonomous coding agent twice refused weaker
specs, and how the final objection was closed — are in
`references/security.md`.

1. **Localhost only.** The server binds 127.0.0.1; the only way in is the
   user's own SSH tunnel.
2. **Token auth.** Every endpoint except `/ping` requires an
   `X-Hand-Token` header matching a random 32-byte token generated at
   install time and stored only in `token.txt` next to the server.
   Failed attempts are logged.
3. **Launch whitelist.** The `launch` action starts only programs listed
   in `whitelist.txt`. Everything else is refused, loudly.
4. **Windows-key block.** The `key` action rejects Windows-key combos
   and Ctrl+Esc — otherwise Win+R would open the Run dialog and silently
   void the whitelist. (This binds only the hand; the user's own
   keyboard is untouched.)
5. **Visible indicator + user kill switch.** An always-on-top window
   shows RUNNING/STOPPED whenever the service is up, with Start/Stop
   buttons. The user can stop the hand at any moment.
6. **Loud errors.** A failed action returns `ok=false` with the failing
   action's index and reason, and execution stops. Silent partial
   success is how remote-control tools corrupt state.

## Install (on the user's PC, in their session)

1. Copy `scripts/` to a folder on the PC, e.g. `C:\DesktopHand`.
2. Edit nothing yet — run `install-hand.ps1` once. It generates
   `token.txt`, seeds `whitelist.txt`, registers the `DesktopHand`
   logon task, and starts server + indicator.
3. Edit `whitelist.txt` to list the apps the hand may launch.
4. Run `test-hand.ps1` — it must print PASS for all 11 checks
   (auth 401s, shot size/width, batch actions, loud failure, whitelist
   allow/block, Win-key block, UIA, indicator) and finish `ALL PASS`.

## Drive it (from the agent's machine)

Set `DESKTOP_HAND_SSH` (and optionally `DESKTOP_HAND_KEY`,
`DESKTOP_HAND_PROXYCMD`, `DESKTOP_HAND_REMOTE_DIR`), then:

```
python3 scripts/desktop_hand_client.py ping
python3 scripts/desktop_hand_client.py shot            # 1280px JPEG
python3 scripts/desktop_hand_client.py uia '{"foreground":true}'
python3 scripts/desktop_hand_client.py act '[{"type":"activate","process":"msedge"},
                                             {"type":"click_name","name":"Settings"},
                                             {"type":"wait","ms":500},
                                             {"type":"screenshot"}]'
```

Actions: `screenshot` (width/format/quality), `move`, `click`,
`doubleclick`, `key` (SendKeys syntax; Win combos blocked), `type`
(clipboard paste), `launch` (whitelist only), `wait`, `activate`
(by process name or window-title substring), `click_name` (find a UIA
element by visible name in the target/foreground window and click its
centre — prefer this over raw coordinates).

## Operating rules

- **Screenshots are the budget.** Full-size PNG stills of a 1440p/4K
  desktop are megabytes each and dominate every round trip. Always use
  the compressed form (1280px JPEG ≈ 75–100 KB, a few seconds through
  the tunnel) unless you truly need pixel detail.
- **Prefer names over pixels.** Read the UIA tree and `click_name`;
  fall back to coordinates only when UIA has no element, and then
  locate the target with a visual-grounding step and convert its
  0–1000 output to true pixels — eyeballing a downscaled screenshot is
  systematically off.
- **Batch.** One `/act` call with a sequence beats five round trips.
- **Verify by looking.** After a meaningful action, take a screenshot
  or re-read the UIA tree. An `ok=true` with an empty log means your
  request shape was wrong, not that nothing was asked.
- More hard-won lessons (scheduled tasks vs SSH sessions, handing
  coding agents their brief as a file, proxy variants) are in
  `references/operations.md` and `references/connection.md`.

## Limits

- The PC must be on, logged in, and unlocked; the hand cannot cross
  UAC prompts or the lock screen.
- Each see→act cycle takes seconds, not milliseconds — fine for
  occasional GUI work, wrong tool for fast interaction.
- Windows only (PowerShell 5.1 + built-in .NET; no third-party code on
  the PC side).
