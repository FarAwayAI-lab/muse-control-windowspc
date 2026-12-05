# Operations: lessons that cost real time

## Screenshot economics

The single biggest performance factor is the screenshot. A 2560×1440
PNG is 2–6 MB; through a tunnel each "look" costs 45–105 s, and a
see→act→verify loop becomes minutes per click. Compress by default:
1280 px wide JPEG at quality 70 is 75–100 KB and returns in ~3–5 s
with the content still legible. Only request full-size PNG when the
task is literally reading fine print.

## Click coordinates

Screenshots are shown to vision models downscaled. Coordinates
estimated by eye from the downscaled image are systematically wrong
(up to ~1.4× in Y at 1440p). In order of preference:

1. `click_name` via the UIA tree (exact, resolution-independent).
2. Visual grounding on the screenshot → 0–1000 coordinates →
   multiply by (screenWidth/1000, screenHeight/1000).
3. Never raw eyeballing.

## Loud errors, always

An early version of the hand silently executed zero actions and
returned `ok=true` with an empty log when the request used the wrong
field name (`action` instead of `type`) — ten minutes vanished before
anyone looked at the empty log. Rules that came out of it:

- Unknown action types, missing parameters, missing windows, and
  refused launches all return `ok=false` with the action index and
  reason, and stop the batch.
- Treat an empty log as a bug report, not a success.
- The server's own log (`server.log`, rotated at 1 MB) records auth
  failures and listener errors.

## Working with coding agents on the PC

If a local coding agent (e.g. a CLI agent on the PC) builds parts of
your setup:

- **Give it the brief as a file**, and pass a one-line instruction to
  read that file. Passing a multi-line brief as a command-line
  argument gets mangled by `cmd.exe` parsing — the agent receives a
  fragment (in our case, only the heading), asks for the requirements,
  and the unattended run ends having built nothing.
- Unattended runs need the agent's non-interactive approval flag, or
  the first run will hang indefinitely on an approval prompt.
- Such agents may not inherit the system proxy; if downloads fail with
  routing/discovery errors, configure the proxy explicitly for them.
- A "DONE" marker in a build log is not acceptance. Verify the
  artifacts exist, the service listens, and the self-test passes.

## Process hygiene

- Exactly one server instance should exist. The port bind enforces
  this (a second instance fails to listen and exits), and the
  scheduled task uses *IgnoreNew* for multiple instances.
- After any reinstall or VM/host restart, verify: task registered,
  port listening, indicator present, one `ping` through the tunnel.
- File transfers to the PC over SSH: very long one-line commands get
  truncated by the channel. For files beyond a few KB, split into
  small base64 chunks and append them with a byte-append script on
  the PC side, then verify the final byte count.
