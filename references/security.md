# Security design — and how it got that way

The first working version of this hand was a file-polling agent with no
authentication at all: any process that could write into its folder
could drive the desktop. It worked, and it was not shippable as a
pattern for other people's AIs. The resident HTTP version was therefore
specified with controls — and the build history is instructive:

- **Attempt 1** (unauthenticated API, arbitrary launch): the autonomous
  coding agent given the spec **refused to build it**. A hidden,
  logon-resident, unauthenticated service that can screenshot, type,
  and launch anything is a risk even bound to localhost, because any
  local process in the session can issue commands. It proposed the
  secure variant instead: token auth, launch whitelist, visible
  indicator, start/stop control.
- **Attempt 2** (the secure variant): the same agent **refused again**,
  on a sharper point: the `key` action can send Win+R, opening the Run
  dialog and executing arbitrary commands — the launch whitelist is
  void while a synthetic keyboard can walk around it.
- **Resolution**: the user ruled that the hand's `key` action must
  reject Windows-key combos and Ctrl+Esc. The whitelist then actually
  binds, ordinary shortcuts (Ctrl+C/V, Enter, arrows, function keys)
  still work, and the user's own physical keyboard is completely
  unaffected — the block lives inside the hand's action handler, not
  in the OS.

Takeaways for anyone adapting this design:

1. **Whitelists must be evaluated against every action type**, not
   just the obvious one. Keyboard synthesis, clipboard paste into a
   terminal, and "open file" dialogs are all launch paths in disguise.
   (Residual honesty: `type` pastes text wherever focus is; if the
   user themselves leaves a terminal focused, pasted text can run.
   The controls bound the *hand's own* initiative — they do not make
   an authenticated operator harmless. The token holder is trusted;
   the controls exist so that nothing *else* is.)
2. **Localhost is not an auth model.** Session-local malware and
   curious software share localhost with you. Token auth is cheap;
   ship it.
3. **Visibility is a control.** The always-on-top indicator with a
   working Stop button converts "a service the AI runs on my PC" into
   something the user can see and end. If your design hides from the
   user, expect both users and reviewer agents to refuse it.
4. **Refusals from builder agents are signal, not friction.** Both
   refusals above identified real bypasses. The fix was never to argue
   the agent down; it was to close the hole and re-specify.
5. **Token hygiene.** The token is generated on the PC at install,
   stored in one file, fetched by the client over the SSH channel
   once, cached with mode 600, and never printed, logged, or committed
   (see `.gitignore`).
