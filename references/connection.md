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

## Setting up the network path (step by step)

The one-bullet version above, expanded into the order that actually works:

1. **Install Tailscale on both ends** — the PC and the machine your agent
   runs on — and sign both into the *same* tailnet. The agent joins as its
   own device, never with the owner's interactive login shared around.
2. **Note the PC's tailnet address** (its `100.x.y.z` IP or MagicDNS
   name). This address is stable across reboots and network changes;
   do not substitute the PC's LAN address, which is neither reachable
   from outside the home nor stable.
3. **Enable OpenSSH Server on the PC** (Windows Settings → Optional
   features, or `Add-WindowsCapability`), authorize the agent's public
   key as described above, and verify a plain SSH login from the agent's
   machine *before* involving the hand at all. If SSH doesn't work,
   nothing downstream will.
4. **Install and start the hand** (see the install script), confirm it
   answers on the PC itself: `GET http://127.0.0.1:8765/ping`.
5. **Bring up the tunnel** with the client script and confirm `/ping`
   through it from the agent's side. Only then try a screenshot.

Troubleshooting order when it fails: tailnet up on both ends? → SSH
login works? → hand listening on the PC? → tunnel alive? Test each
layer separately; do not debug the hand through a broken tunnel.

## If you can't (or won't) use Tailscale

The requirement is *a private, authenticated path between the agent and
the PC* — Tailscale is the reference implementation, not the only one:

- **Headscale** — the self-hosted control server for the same Tailscale
  clients; identical setup afterwards, for people who want no third
  party in the loop.
- **Same LAN** — if your agent runs on a home server, plain SSH over the
  LAN works. You lose reachability from outside the home and address
  stability; acceptable for a fixed home setup.
- **SSH tunnel via a relay you control** — if the agent already reaches
  a VPS and the PC can SSH out to it, a reverse tunnel (`ssh -R`) from
  the PC to the relay gives the agent a path in. More moving parts;
  keep the relay's access locked to your own keys.

**Never** substitute a public port-forward for any of the above. The
hand's token is a second factor for an already-private channel, not a
licence to expose the port to the internet.

## Lock the channel down

- On the tailnet, use ACLs/tags so the agent's device can reach *only*
  the PC (and only the SSH port, if your setup allows splitting it) —
  not the owner's whole network.
- The hand's launch whitelist and token stay as configured in the
  security reference; the channel being private is not a reason to
  loosen either.
