---
name: worktree-closedown
description: Close down a finished git worktree WITHOUT losing the Claude session transcripts that ran inside it — relocate them into the primary checkout's project slug first, then remove the worktree. Use whenever a work stream in a worktree is finished and the worktree should go away, when Claude Code's built-in prompt offers to clean up a worktree (decline it and run this instead), or when asked to recover/inspect sessions from an already-removed worktree.
---

# Worktree closedown: preserve transcripts, then remove

## Why this exists

Transcripts for sessions launched *inside* a worktree live under that
worktree's own cwd slug in `<CLAUDE_CONFIG_DIR>/projects/`. Removing the
worktree orphans them: the `--resume` picker is keyed to the current cwd, so
from the primary checkout those sessions simply don't appear, and the
periodic transcript cleanup (`cleanupPeriodDays`, default 30 days) purges
them eventually — observed on this machine as an emptied slug dir. Claude
Code's built-in "clean up the worktree?" prompt does none of this
preservation. **Decline that prompt** and follow this procedure, which
merges the transcripts into the primary checkout's slug so they stay
inspectable and resumable, then removes the worktree.

(Sessions that started in the primary checkout and only *entered* a worktree
mid-session — EnterWorktree, `isolation: "worktree"` agents — already
transcribe under the primary slug and need nothing from this skill.)

A fail-open safety net also exists: the `preserve-worktree-transcripts.sh`
hook (SessionEnd, plus PreToolUse on ExitWorktree — see
settings.shared.json) copies a worktree-hosted session's transcripts to the
primary slug automatically. Those raw copies still carry the worktree's cwd
fields, so they're inspectable but not cleanly resumable — this skill's
relocate-and-rewrite remains the proper closedown; the hook only makes
forgetting it non-fatal.

**First choice: `worktree-closedown <repo-path> <branch>`.** One command,
pre-approved in every context (`Bash(worktree-closedown:*)`), that does this
whole skill for a finished branch: it refuses unless the target is a linked
worktree on a non-default branch, `origin/HEAD` is set, the tree and every
submodule are clean (no changes, no local-only commits), the branch is merged
(its tip is in `origin/<default>`, or a merged PR's head SHA equals the local
tip or contains it, so nothing is local-only; or, with `--landed-via <PR>`,
the branch's work landed inside that other merged PR: the PR's merge commit
is in `origin/<default>` and either merging the branch into it changes
nothing or, file by file, every changed file is identical there or has all its
lines in the landed file with no removed line surviving, a refusal printing the
differing files and lines), a detached HEAD is accepted when it is an ancestor
of `origin/<default>` (address it by worktree path), and no claude session is running there; then it relocates the
transcripts across every context, runs `wt remove <branch> -D -y
--foreground` (or, when wt refuses for submodules, the `rm -rf` + `prune`
route of step 6), and prints what it moved and deleted. It never touches a
remote. The second argument may be an absolute worktree path instead of a
branch; `--dry-run` runs every check and changes nothing. Agents use it
instead of a raw `wt remove` / `git worktree remove`; **when it refuses,
report the reason, don't force the removal another way** (the refusal is the
point: dirty, unmerged or in-use). Source: `scripts/worktree-closedown` in
dotfiles, on PATH via `~/bin`.

**Superseded or abandoned work: `--keep-branch`.** For a worktree whose branch
is not merged and will not be (an abandoned prototype, a superseded lane),
`worktree-closedown --keep-branch <repo-path> <branch>` accepts whatever the
merge or push state: the tree must be clean and HEAD attached, and only the
worktree is removed (transcripts relocated, `wt remove --no-delete-branch`).
The local and the remote branch are never deleted, and the branch ref keeps
every commit, so nothing is lost. It prints the branch, the tip and whether
origin has the same tip, a different one or none, as information only.
Deleting the branch later is a separate, deliberate decision. It refuses a
dirty worktree, a detached HEAD and `--landed-via`.

The rest of this skill is the fallback and recovery path: a branch not yet
merged that should go anyway (the operator's call), repos without worktrunk,
an already-removed worktree, and the Desktop caveat (step 4).

**With worktrunk by hand, `wt remove <branch>` (or `wt merge`).** Its
pre-remove hook (`src/.config/worktrunk/config.toml` in dotfiles) runs
`worktree-relocate-transcripts`, which is steps 1-3 below scripted across
every context dir, and blocks the removal if it fails or if a claude
session is still running in the worktree. Claude's own worktrees go the same
way via the worktrunk plugin's WorktreeRemove hook. The manual procedure
below remains for repos/machines without worktrunk, for recovering an
already-removed worktree, and for the Desktop caveat (step 4), which the
script only reports.

## Procedure

Definitions: `W` = absolute worktree path, `P` = absolute primary checkout
path (both from `git worktree list`), `CTX` = the session's config dir
(`$CLAUDE_CONFIG_DIR`, fall back to `~/.claude`).

1. **Find the worktree's slug dir(s).** The slug is the cwd path with every
   non-alphanumeric character replaced by `-`. Don't reimplement that
   perfectly — list `$CTX/projects/` and match: the dir whose name equals
   slug(`W`), plus any dir whose name starts with slug(`W`)`-` (sessions
   launched from a subdirectory of the worktree). Nothing found → no
   sessions ever ran there; skip to step 5.

2. **Relocate each session into the primary slug.** Target dir is
   slug(`P`) (or slug of the matching subpath under `P`); `mkdir -p` it if
   new. For every entry in the source slug dir, move `<uuid>.jsonl` AND any
   sidecar dir named `<uuid>/` into the target, overwriting a same-uuid
   entry already there: that's the raw safety copy made by the
   `preserve-worktree-transcripts.sh` hook (SessionEnd / ExitWorktree,
   see settings.shared.json), and the relocated, path-rewritten version
   from this procedure supersedes it. Distinct sessions can't collide —
   uuids are unique.

3. **Rewrite embedded paths.** Each moved `.jsonl` records the worktree path
   in `"cwd"` fields (and possibly other path strings). Rewrite `W` → `P`
   with an exact-string, non-regex replacement, e.g.
   `perl -pi -e 's/\Q<W>\E/<P>/g' <file>` — JSON-safe because both are
   plain absolute paths with no characters needing JSON escaping.

4. **Desktop app caveat.** If any of these sessions ran in Claude Desktop,
   the desktop session record (`~/Library/Application Support/<user-data-dir>/
   claude-code-sessions/**/local_*.json`) also embeds `cwd`/`originCwd` and
   wins on resume — update it with the app quit, per the
   claude-workstation-setup skill. CLI-only sessions need nothing more.

5. **Check submodules for unsaved work** (skip if the repo has none, i.e. no
   `.gitmodules`). A worktree's submodules are separate clones, so the
   worktree's own `git status` can look clean while a submodule holds
   uncommitted edits or local-only commits, and removing the worktree
   destroys both. From `W`:
   `git submodule foreach --recursive 'git status --porcelain; git log --oneline --branches --not --remotes'`.
   Any output other than the `Entering '<path>'` lines means stop: push or
   discard that work deliberately first. This applies
   to the `wt remove` route too, since worktrunk doesn't check submodules
   separately.

6. **Remove the worktree.** With worktrunk, `wt remove <branch>` handles
   submodules itself (verified on wt 0.79). Without it, run
   `git -C <P> worktree remove <W>` from the primary checkout. Prefer that to
   `--force`, which also discards uncommitted state in the worktree itself;
   use `--force` only for genuinely disposable state, and say so. Delete the
   branch only if its PR is merged: `git -C <P> branch -d <branch>`. A
   squash-merged branch needs `-D`, after confirming the PR is merged.
   Otherwise never `rm -rf` a worktree directly: git keeps metadata in
   `<P>/.git/worktrees/` that `git worktree remove` cleans up. The one
   exception is the submodule case below.

   **Submodule case (repos with a `.gitmodules`).** `git worktree remove`
   refuses with `working trees containing submodules cannot be moved or
   removed`. This is the step that has been leaving dangling worktrees in the
   exxo repos (the vendored `.claude/vendor/skills` submodule): the refusal
   gets read as a blocker and the worktree is abandoned. It is not one. The
   correct closedown is:

   1. Confirm the worktree is clean: `git -C <W> status --porcelain` prints
      nothing, and step 5's submodule check found no unsaved work.
   2. Confirm the branch is merged (PR merged, or `git -C <P> branch --merged`
      lists it; a squash-merged branch needs the PR check).
   3. Relocate transcripts per steps 1-4 above.
   4. `rm -rf <W> && git -C <P> worktree prune`

   `prune` drops the now-dangling `<P>/.git/worktrees/<name>` metadata,
   including the submodule clones under its `modules/` dir, so nothing is
   left behind. Then delete the merged branch as above. If any precondition
   fails (dirty status, unmerged branch), stop and report rather than
   deleting.

   **Partial submodule gitdir.** In a repo with `submodule.recurse=true`
   (theparentedit), `wt switch --create` can produce a worktree whose gitdir's
   `modules/<submodule path>/` holds only `config`; reset/checkout then fails
   with "not a git repository", and the step 5 check reads nothing real. Delete
   that partial directory and run `git submodule update --init` in `<W>`.

7. **Report** what was preserved (session uuids, target slug) and what was
   removed, so the closedown is auditable from the conversation.

## Recovering sessions from an already-removed worktree

Same as steps 1–4: the orphaned slug dir usually still exists under
`$CTX/projects/` (until `cleanupPeriodDays` catches it) even though the
worktree is gone — find it by the old path's slug and relocate. If the slug
dir is already empty, the transcripts are gone; say so plainly.
