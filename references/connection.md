# Connection layer: reaching the PC, and reaching its desktop

Two different problems are routinely confused:

1. **Reaching the machine** — a shell. Solved by SSH.
2. **Reaching the desktop** — the interactive session where the user's
   windows live. SSH cannot do this; a logon-session resident service
   (the hand) can.

## Network path

- Put the PC and the agent's machine on one **Tailscale** tailnet.
  This gives the PC a stable private address with no port forwarding
  and no public exposure.
- Enable the Windows **OpenSSH Server** on the PC and authorize the
  agent's public key (for an administrator account the file is
  `C:\ProgramData\ssh\administrators_authorized_keys`, and it needs
  restrictive ACLs or sshd ignores it).
- If the agent's egress must traverse an HTTP CONNECT proxy, wrap ssh
  with a `ProxyCommand` (the client supports this via
  `DESKTOP_HAND_PROXYCMD`). Read proxy credentials from the environment
  at runtime; never hardcode them — they rotate.

## Session model (the part everyone gets wrong)

- An SSH login is **session 0**: no desktop, no windows, GUI calls go
  nowhere. Anything started from an SSH shell dies with the session and
  cannot show a window to the user.
- The hand's server must run in the user's **interactive session**.
  The reliable launcher is a **scheduled task**: trigger *At logon*,
  principal = the user, logon type *Interactive*. Tasks survive SSH
  teardown; `Start-Process` from an SSH shell does not.
- The server must start **hidden** (its console would otherwise sit on
  the desktop): launch it through a tiny VBScript wrapper
  (`run-hidden.vbs`, window style 0). Note that
  `powershell -WindowStyle Hidden` is not enough when Windows Terminal
  is the default console host — the VBS launcher is.
- The indicator window is the deliberate exception: it must be visible,
  so it runs as its own hidden-console PowerShell whose only surface is
  the WinForms status window.

## Tunnel

The agent keeps one persistent SSH connection with
`-L <local>:127.0.0.1:8765` and talks HTTP to the local end. The client
in `scripts/` manages the tunnel (pidfile, liveness via `/ping`,
restart on failure). One tunnel serves every request; do not open a
fresh SSH connection per action.
