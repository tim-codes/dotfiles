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
claude-machine-sync --peer macbook-m2max --apply    # sync both ways
```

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
| Memory index | `projects/<slug>/memory/MEMORY.md` | Union of lines: the local file, then the lines only the peer has. |
| Other memory files, plans, todos, tasks, tool results | the context's `projects/`, `plans/`, `todos/`, `tasks/` | The newer file wins (`rsync --update`). |
| Durable scratch | `~/scratch/claude/` | The newer file wins. `node_modules/`, `.git/`, `.turbo/`, `.next/`, `__pycache__/`, `.venv/` and `target/` are skipped. |
| Notes | `~/claude/*.md`, `handoffs/`, `briefs/`, `kickoffs/` | The newer file wins. `fs-breach-log.md` merges as a union of lines. |

Contexts: `~/.claude`, `~/.claude-personal`, `~/.claude-reserve`, `~/.claude-exxo`,
`~/.claude-exxo-personal` and `~/.claude-exxo-openrouter`. A context is synced only
when its directory exists on both Macs (`scripts/claude-contexts` creates them). A
subdirectory that is a symlink on either side is skipped, because the context it
points at carries the data. Today that is the exxo-personal overlay, which
shares `~/.claude-exxo`.

Never copied: credentials and login state (`.credentials.json`, `.claude.json`, any
file whose name contains token, secret, auth or credential, keys, `.env` files),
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

## Working notes: `~/dev/exxo` layout map, 22 Dec 2026

The map was taken before the M2 was aligned to the Air. Repos are matched by
their `origin` remote, searched with `find -name .git -maxdepth 4`.

- **At a different path on the M2** (each moves to the Air's path):

  | Repo | M2 | Air |
  | --- | --- | --- |
  | exxo-infra | `exxo-infra` | `platform/exxo-infra` |
  | exxo-infra worktrees | `exxo-infra-claude-*` (55, siblings of the main checkout) | `platform/exxo-infra-claude-*` |
  | mailkit | `mailkit` | `platform/mailkit` |
  | exxo-platform-agent | `exxo-platform-agent` **and** `platform/exxo-platform-agent` | `platform/exxo-platform-agent` |

  The M2's top-level `exxo-platform-agent` is a second, older clone. It is
  clean, 5 behind `origin/main` and has no worktrees. It is not moved, because
  the target path is taken; it is left for Tim to delete.
- **Only on the M2:**
  - repos: actions, exxo-scraper, gaia-loadout, h2gc/h2gc-data,
    project-neo-bizdev-agent, theparentedit, tinkerkit;
  - local repos with no remote: estate-docs, haste/haste-app,
    neo-market-research.
- **Only on the Air:** foundations, parentedit.
- **Stray non-repo items on the M2's top level:**
  - `AdobeStock_132188331.jpeg`;
  - the October handover and resume notes (`*-handover-2026-10-09.md`,
    `parentedit-mailkit-resume-2026-10-09.md`, `therenaway-resume-2026-10-11/`);
  - `exxo-repo-agent-migration.md`;
  - `exxo-infra-ch424-grants-uncommitted.patch`;
  - `exxo-tools-wt/`, `skills-wt/` and `picnic/`.

  The Air has none.

## Caveats

- A session's working directory sets its project slug. A repo checked out at a
  different path on each Mac therefore has two slugs. Its transcripts sync, but
  `--resume` on the other Mac lists them only from the matching path. On
  22 Dec 2026 this applied to exxo-infra: `~/dev/exxo/platform/exxo-infra` on the
  Air and `~/dev/exxo/exxo-infra` on the M2.
- A `.diverged-<host>.jsonl` copy carries the same session id as the original, so
  the resume picker can show it as a second entry.
- The secret-name filter also applies to memory notes. A note such as
  `1p-secret-cache.md` or `gaia-credential-naming.md` stays on the machine
  that wrote it, while the merged `MEMORY.md` on the other machine still
  lists it. On 22 Dec 2026, 25 such notes did not sync.
- Both ends must run macOS, because the script relies on BSD `stat` and `date` and
  on openrsync.
