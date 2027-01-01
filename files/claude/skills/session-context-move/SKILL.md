---
name: session-context-move
description: Move a running Claude Code session from one account context to another (exxo to reserve, say) with its conversation intact, by copying its transcript into the target context and resuming it there. Use when Tim says a session is burning a context's usage and must switch context, when asked to "move", "migrate" or "switch" a session, a leader or its builders to another context, or when `claude-kickoff --resume` answers "No conversation found".
---

# Move a session to another account context

A session's transcript lives under the config directory of the context it was
started in (`~/.claude-<context>/projects/<slug>/`). Another context cannot
resume it until the transcript is there too. There is no tool for this: the
move is a copy, then `claude-kickoff --resume`. Established with Tim on
1 Jan 2027, when an exxo leader and two builders were moved to reserve.

`claude-kickoff --resume … --dry-run` passes even when the transcript is
missing from the target context, so a clean dry run proves nothing here.

## Standing approvals (Tim, 1 Jan 2027)

Once Tim has asked for a session to be moved, do all of this without asking:

- Exit the session being moved (after the clean stop below).
- Copy its transcript and session folder into the target context.
- On the dialog "This session belongs to another account", choose
  **Copy to <account> and continue**.
- On the dialog that follows ("Continuing this conversation in a new account
  shares its history, including the files that Claude read, with that
  account"), choose **Continue**. Tim: "in future yes do this yourself".

These cover the session Tim named and the sessions it leads. They do not cover
moving a session nobody asked to move.

## Procedure

For each session to move. A leader moves its builders first and itself last.

1. **Clean stop.** Ask the session to let running lanes reach a commit, start
   nothing new, stop or confirm exited every background task, commit
   everything, and reply with its session id and live working directory. Its
   dev servers stay up: see "Dev servers" below.
2. **Find its pane.** `tmux list-panes -t <window> -F '#{pane_id} #{pane_current_path} #{pane_title}'`.
   Confirm with `tmux capture-pane -p -t <pane>` that its prompt box is empty.
3. **Exit it.** `tmux send-keys -t <pane> -l "/exit"`, then Enter as a separate
   call. The pane closes with the session when claude was the pane's own
   process.
4. **Copy the transcript.** The slug is the working directory with every `/`
   replaced by `-`. Copy both the `.jsonl` and the folder of the same name
   (subagents and tool results), keeping the source in place:

   ```bash
   mkdir -p ~/.claude-<target>/projects/<slug>
   cp -Rp ~/.claude-<source>/projects/<slug>/<session-id> \
          ~/.claude-<source>/projects/<slug>/<session-id>.jsonl \
          ~/.claude-<target>/projects/<slug>/
   ```

   Copy only after the session has exited: the transcript grows until then.
5. **Resume in the target context**, in a new pane that stays open if the
   launch fails, so the error can be read:

   ```bash
   tmux split-window -d -t <window> -c <cwd> \
     "zsh -lc 'claude-kickoff <prompt.md> --account <target> --resume <session-id> --cwd <cwd>; echo exit=\$?; exec zsh'"
   ```

   `<prompt.md>` needs only `context`, `model` and `effort` in its
   frontmatter; its body is not used on a resume. Choose the model the moved
   session should run on (Opus at medium effort for an orchestrator).
6. **Answer the two dialogs** with `tmux send-keys` (Down or Up to the option,
   capture the pane to check the selection, then Enter): "Copy to <account>
   and continue", then "Continue". The second dialog opens with "Go Back"
   selected.
7. **Confirm and instruct.** Capture the pane until the prompt box is empty,
   then type the first instruction (text with `-l`, Enter separately, capture
   to confirm). The resumed session shows as "Branched session".

## Moving the session you are in

A session cannot exit and resume itself. Write a script that does steps 4
and 5, prints each step as it goes, and hand it to Tim to run after he types
`/exit`. Before he exits, write down where the resumed session will read it
what must be restarted (below).

## What does not survive the move

- **Background tasks and watches** of the moved session stop when it exits.
  The resumed session restarts its bounded watches.
- **Message addresses.** The resumed session has a new name and a new socket,
  `uds:/tmp/cc-socks/<claude pid>.sock`. Names resolve only within a context;
  socket addresses work across contexts (tested both ways, 1 Jan 2027). After
  the move, send the new address to every agent it works with: by
  `SendMessage` to their socket, or typed into their tmux pane. Ask each for
  a one-line reply to prove the route. Keep a file inbox and a report file
  under `~/scratch/claude/<topic>/` as the fallback.
- **The task list** may not move. Have the session write its open work to its
  report file first.
- **Account-bound connectors** (claude.ai docs, Linear, Notion, Figma sign-ins)
  belong to the account. Check what the target context provides
  (`claude-kickoff … --dry-run` prints `provides`), and leave work that needs
  the old account with a session that stays in it.
- **Pre-approved actions** recorded in the old transcript may prompt again.

Machine-level logins are unaffected: `gh`, SSH, `agent/run` and the secret
cache belong to the machine, not the context.

## Dev servers

A resumed session is the same session, so the dev servers, tmux windows and
panes it started are still its own. Tell it so in its first instruction: list
them, confirm each is alive, start no second copy, and stop them itself when
the work ends. If a move has to be a fresh session instead, the handover names
each window, pane and port, and the successor adopts them explicitly. Never
leave a predecessor's servers orphaned (Tim, 1 Jan 2027).

## If the copy route is not possible

Start a fresh session in the target context from a written handover: the
outgoing session writes one file a successor with none of its context can work
from (worktrees and head commits, plan and task state, verification commands,
rules in force, evidence paths, dev stack, inboxes), and `claude-kickoff`
launches the successor with a prompt that points at it. This loses the
conversation, so prefer the copy.
