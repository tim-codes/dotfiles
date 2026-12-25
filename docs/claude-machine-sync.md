# Syncing Claude state between the Macs

`scripts/claude-machine-sync` (on PATH as `claude-machine-sync` after `restow`) makes a
new Claude session on either MacBook start from the same history, memory and scratch
as the other. It is a union in both directions over ssh: nothing is deleted, and a
newer file never loses to an older one.

## Run it

From either Mac (the M2 is `macbook-m2max` in `~/.ssh/config`; from the M2 use the
Air's host name):

```sh
claude-machine-sync --peer macbook-m2max            # dry run: survey and report
claude-machine-sync --peer macbook-m2max --check    # drift only: exit 1 if the Macs differ
claude-machine-sync --peer macbook-m2max --apply    # sync both ways
```

`--check` copies nothing. It exits 1 when there is drift, which is any of:
files to move, a directory missing on one side, a transcript or memory conflict,
notes to merge, a `MEMORY.md` link that does not resolve, or a repo checked out
at a different path under `~/dev`. It exits 0 when the Macs are in step. It is
the groundwork for running the sync automatically later. A diverged transcript
always counts as drift, because the pair stays as two files by design.

Then run `~/dev/dotfiles/scripts/claude-sync` on each machine if its dotfiles
checkout moved: settings, CLAUDE.md, skills and MCP servers come from this repo,
not from the sync.

Read the dry run before `--apply`. It lists transcripts that grew on one side,
diverged transcripts, `MEMORY.md` files to merge and memory files where the newer
copy will win, then the file counts each directory would send each way.

## What moves

| Data | Where | Rule |
| --- | --- | --- |
| Session and subagent transcripts | `~/.claude*/projects/**/*.jsonl` | A transcript that extends the other side's (same leading bytes) wins, whatever the mtime. Diverged ones stay on both sides, and each side also gets the other's copy as `<id>.diverged-<host>.jsonl`. |
| Memory index | `projects/<slug>/memory/MEMORY.md` | Union of lines: the local file, then the lines only the peer has. Each run lists any index link that does not resolve, on both Macs. |
| Memory notes | `projects/<slug>/memory/*.md` | The newer file wins. These notes sync whatever their name says (for example `gaia-credential-naming.md`), because memory holds references, never values. As a safety net, a note is held back in both directions, and reported, if its content looks like a secret value: a private-key header, a known token prefix (`sk-`, `ghp_`, `xox?-`, `AKIA`, …), or a long mixed-case value after `=` or `:`. |
| Plans, todos, tasks, tool results | the context's `projects/`, `plans/`, `todos/`, `tasks/` | The newer file wins (`rsync --update`). |
| Durable scratch | `~/scratch/claude/` | The newer file wins. `node_modules/`, `.git/`, `.turbo/`, `.next/`, `__pycache__/`, `.venv/` and `target/` are skipped. |
| Notes | `~/claude/*.md`, `handoffs/`, `briefs/`, `kickoffs/` | The newer file wins. `fs-breach-log.md` merges as a union of lines. |

Contexts: `~/.claude`, `~/.claude-personal`, `~/.claude-reserve`, `~/.claude-exxo`,
`~/.claude-exxo-personal` and `~/.claude-exxo-openrouter`. A context is synced only
when its directory exists on both Macs (`scripts/claude-contexts` creates them). A
subdirectory that is a symlink on either side is skipped, because the context it
points at carries the data. Today that is the exxo-personal overlay, which
shares `~/.claude-exxo`.

Never copied: credentials and login state (`.credentials.json`, `.claude.json`, any
file outside `memory/` whose name contains token, secret, auth or credential, keys,
`.env` files),
anything `claude-sync` generates (`settings.json`, a context's `CLAUDE.md`), and
runtime state (plugins, caches, `history.jsonl`, shell snapshots, sessions,
telemetry, IDE locks, lock files). The script copies only the subdirectories listed
above, so it never reads the rest of a context.

## Where to look afterwards

- Backups of every file a run replaced, on the machine where it was replaced:
  `~/.local/state/claude-machine-sync/backup/<run>/<path>`.
- Run files, on the machine that ran it:
  `~/.local/state/claude-machine-sync/runs/<run>/`. They hold the file lists,
  conflict classes and rsync's itemised output. They contain names only, never
  file contents.

## Canonical `~/dev` layout

Both Macs use the Air's layout, and `--check` reports any repo whose path differs.
The layout matters because the session's working directory sets the project slug.
A repo checked out at a different path on each Mac gets a different slug, so
`--resume` on one Mac does not list the other's sessions. The fix is to move the
checkout, never to remap slugs in the sync.

Platform repos live under `~/dev/exxo/platform/`: `exxo-infra`,
`exxo-platform-agent` and `mailkit`. Their worktrees sit beside them as
`platform/<repo>-claude-<topic>`. Product repos keep their own group folders,
such as `~/dev/exxo/h2gc/`.

### Alignment, 22 Dec 2026

The map was taken first. Repos were matched by their `origin` remote, searched
with `find -name .git -maxdepth 4`.

- **Moved on the M2:**
  - exxo-infra and its 55 worktrees, from `~/dev/exxo/` to
    `~/dev/exxo/platform/`;
  - mailkit, to `platform/mailkit`.

  `git worktree repair` was run from the main checkout and from each worktree.
- **Old path references** were changed to the new paths in machine-local files
  only, with backups in
  `~/.local/state/claude-machine-sync/backup/layout-20261222/`:
  - the `agent.env` of h2gc-portal (which sets `EXXO_INFRA_PATH`) and of
    exxo-platform-agent;
  - h2gc-portal's `.claude/settings.local.json`;
  - the `.claude.json` project keys and path strings of four contexts.
- **Claude project and scratch slugs** `-Users-tim-dev-exxo-exxo-infra*` and
  `-Users-tim-dev-exxo-mailkit*` were merged into their `platform` slugs on both
  Macs, then removed.
- **Not changed** (left for Tim):
  - The M2's top-level `exxo-platform-agent` is a second, older clone: clean,
    5 commits behind `origin/main`, no worktrees. It was not moved, because the
    target path is taken. It can be deleted.
  - **Only on the M2:**
    - repos: actions, exxo-scraper, gaia-loadout, h2gc/h2gc-data,
      project-neo-bizdev-agent, theparentedit, tinkerkit;
    - local repos with no remote: estate-docs, haste/haste-app,
      neo-market-research.
  - **Only on the Air:** foundations, parentedit.
  - **Stray non-repo items on the M2's top level:**
    - `AdobeStock_132188331.jpeg`;
    - the October handover and resume notes;
    - `exxo-repo-agent-migration.md`;
    - `exxo-infra-ch424-grants-uncommitted.patch`;
    - `exxo-tools-wt/`, `skills-wt/` and `picnic/`.

    The Air has none.

### Alignment, 25 Dec 2026

`--check` against the M2 still found two repos at different paths:

- **exxo-platform-agent:** the M2's older top-level clone (`~/dev/exxo/exxo-platform-agent`,
  clean, 5 commits behind, no worktrees) was deleted on Tim's instruction. The
  canonical checkout is `platform/exxo-platform-agent` on both Macs.
- **content-mesh:** moved on the M2 from `~/dev/content-mesh` to
  `~/dev/oss-ref/content-mesh`, the Air's path. Its local branches and
  uncommitted changes moved with it; it has no worktrees, and no Claude
  sessions were recorded under the old path.
- **theparentedit:** moved on the Air from `~/dev/exxo/parentedit` to
  `~/dev/exxo/theparentedit`, the M2's path and the GitHub name since 2 Nov.
  Its remote and absolute `.env` symlinks were repointed, and the old Claude
  slugs (`-Users-tim-dev-exxo-parentedit`, `-parentedit-gcp-runners`) were merged
  into `-Users-tim-dev-exxo-theparentedit`, with a backup in
  `~/.local/state/claude-machine-sync/backup/theparentedit-rename-20261225/`.

exxo-infra was already aligned (22 Dec).

## Caveats

- APFS is case-insensitive, so one project can be spelt `-Users-tim-Claude` on one
  Mac and `-Users-tim-claude` on the other. That happens when the session was
  started from `~/Claude` rather than `~/claude`. The sync matches slugs without
  regard to case and keeps each side's own spelling, so nothing is lost. The
  spelling difference stays visible, though; start sessions from `~/claude` to
  avoid it.
- A `.diverged-<host>.jsonl` copy carries the same session id as the original, so
  the resume picker can show it as a second entry.
- On the M2, two exxo-infra worktrees,
  `exxo-infra-claude-deployer-logging-config-writer` and
  `exxo-infra-claude-h2gc-synthetics-user`, have an uninitialised
  `.claude/vendor/skills` submodule: its gitdir holds only a `config` file, so
  `git status` fails in them. This predates the move.
- Both ends must run macOS, because the script relies on BSD `stat` and `date` and
  on openrsync.
