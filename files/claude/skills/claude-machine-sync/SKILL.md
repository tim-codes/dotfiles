---
name: claude-machine-sync
description: Sync Claude state (transcripts, auto-memory, plans, todos, tasks, ~/scratch/claude, ~/claude notes) between Tim's two MacBooks with scripts/claude-machine-sync, and check the ~/dev checkout layout matches. Use before switching Macs ("switch to the M2", "sync up the Macs", "hand over to the Air"), after working on the other Mac, when a resume picker is missing sessions from the other machine, or when Tim says "/claude-machine-sync". Personal-only skill.
---

# Sync Claude state between the Macs

Tim works on two MacBooks: the Air and the M2 (`macbook-m2max` in
`~/.ssh/config`). They are meant to give the same Claude experience, and local
Claude state is the one thing that drifts. `claude-machine-sync` (dotfiles
`scripts/claude-machine-sync`, on PATH after `restow`) keeps them in step. Read
`~/dev/dotfiles/docs/claude-machine-sync.md` for what moves and how conflicts
resolve; this skill is the procedure.

## Procedure

1. **Pick the peer.** From the Air, `--peer macbook-m2max`. From the M2, the
   Air's ssh host name (see `~/.ssh/config` on the M2). Confirm it answers:
   `ssh -o ConnectTimeout=10 <peer> true`. If it doesn't, the other Mac is
   asleep, offline or off the tailnet: say so and stop.
2. **Check first, read-only:**
   `claude-machine-sync --peer <peer> --check`. It copies nothing and exits 1
   on drift. Relay the summary line: files to move, conflicts, notes to merge,
   dangling `MEMORY.md` links, and repos at different paths.
3. **Layout drift** (a repo at a different path under `~/dev`) changes Claude
   project slugs, so `--resume` on one Mac won't list the other's sessions.
   Fix it by moving the checkout to the canonical path in the doc's "Canonical
   `~/dev` layout" section, never by remapping slugs. Before moving: check the
   repo for uncommitted work, unpushed branches and worktrees, and for Claude
   slugs under the old path (`find ~/.claude-*/projects ~/scratch/claude
   -maxdepth 1 -iname '<old-slug>*'`). A repo with worktrees needs
   `git worktree repair` after the move. Record the move in the doc.
4. **Dry run, then apply.** `claude-machine-sync --peer <peer>` (the default is
   a dry run) and read its list of transcripts that grew, diverged transcripts,
   `MEMORY.md` merges and newer-wins memory files. Then
   `claude-machine-sync --peer <peer> --apply`. It runs for minutes on a large
   scratch set; run it in the background (`run_in_background`, bounded with
   `timeout 3600`) and wait for it rather than holding the session.
5. **Afterwards:** run `~/dev/dotfiles/scripts/claude-sync` on a Mac whose
   dotfiles checkout moved (settings, CLAUDE.md, skills and MCP servers come
   from dotfiles, not from this sync). Re-run `--check`; it should exit 0
   apart from sessions still live on either side.

## Rules

- Never delete on either Mac to "fix" a difference. The sync never deletes;
  replaced files are backed up under
  `~/.local/state/claude-machine-sync/backup/<run>/` on the Mac where they
  were replaced.
- A `.diverged-<host>.jsonl` file is expected when a session was resumed on
  both Macs. Keep both copies.
- Close Claude sessions on the Mac being synced from before `--apply` where
  possible; a transcript still being written shows up as drift again next run.
- Run the sync from Tim's personal shell context. Commands handed to Tim come
  as fish (his terminal) and zsh (the `!` prompt) forms.
- Credentials, `.claude.json`, `.env` files and anything `claude-sync`
  generates are never copied; don't try to copy them by hand either.
