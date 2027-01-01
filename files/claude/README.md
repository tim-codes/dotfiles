# Claude Code config

The baseline used to be a single `settings.json`. It's now split into
fragments that `scripts/claude-sync` deep-merges with jq (`.[0] * .[1]`,
account wins, nested objects merge key-wise) and writes to
`~/.claude-<account>/settings.json` — still **copied, not symlinked**:
symlinking made the live user file *be* the repo file, and Claude Code writes
to that file, so the repo was perpetually dirty.

- `settings.shared.json` — the baseline applied to every context.
- `settings.personal.json` — the personal-context fragment, currently `{}`.
- `settings.shared.json` also enables `exxo-common@exxo-skills` and registers
  the `exxo-skills` marketplace in every context (Tim, 2026-11-03, so
  `claude-design-workflow` / `working-with-figma` reach personal).
- `settings.exxo.json` — the exxo-context fragment, currently `{}`.
- **Context parity (Tim, 2026-11-21, for quota interoperability):** personal,
  reserve, exxo and exxo-personal get the same plugins (`exxo-mantine`
  included), Exxo cloud grants, CLAUDE.md, MCP servers and skills, all from
  `settings.shared.json` / `CLAUDE.md.shared` / `mcp.shared.json`. What stays
  per context is account-bound: logins and the claude.ai connectors
  (`reauth-needed.toml`), the `exxo-openrouter` overlay (backend, denies,
  disabled servers), and the homelab `run-with-secrets` skill, kept out of
  the curated contexts because it collides with `exxo-common`'s.

Permissions are the one place the merge is not "account wins": `allow`,
`deny` and `ask` are concatenated across the fragments (`SETTINGS_MERGE` in
`claude-sync`), since jq's `*` would let the exxo array replace the shared
one. `settings.shared.json` holds the global read-only allow set and the
deny floor; repos carry only repo-specific grants (the `claude-repo-config`
skill, checked by `scripts/claude-config-audit`, which also runs as a
SessionStart hook in every session).

The earlier rule that personal must never get the exxo marketplace/plugin
(homelab #76, Linear ENG-20) was widened by Tim on 2026-11-03 and fully
retired on 2026-11-21: every plugin and grant above is in every context. Personal and reserve
still need `claude plugin install exxo-common@exxo-skills` once under each
`CLAUDE_CONFIG_DIR` (plugin installs are snapshots).

## Language servers (LSP)

Claude Code gets code intelligence (diagnostics after every edit, go-to-def,
find-references) from LSP servers, delivered exclusively via plugins — there
is no user-level `lsp.json`. `settings.shared.json` enables the official
plugins for TypeScript, Go, Rust and Python
(`*-lsp@claude-plugins-official`), so every context gets them. The server
binaries are the user's responsibility and are persisted in the usual
manifests: `typescript-language-server`, `bash-language-server`, `pyright`
in `scripts/pnpm-globals`; `gopls`, `fish-lsp` in `scripts/brew-update`;
`rust-analyzer` as a rustup component in `scripts/setup-macbook`.

Bash and fish have no official plugin, so the `shell-lsp` plugin under
`plugins/` covers them, served by the `dotfiles` marketplace registered in
`settings.shared.json` as a local-directory source pointing at
`files/claude/plugins/` in this checkout (main-parked, so content is stable —
same reasoning as the Stow symlinks). Plugin installs are SNAPSHOTS copied
into each context's plugin cache, not live references: after editing
`plugins/shell-lsp/`, run `claude plugin update shell-lsp@dotfiles` under
each context's `CLAUDE_CONFIG_DIR` to re-snapshot.

If two enabled plugins declare an LSP server for the same file extension,
the first registered wins and the rest silently never start (a warning shows
in `/plugin`) — which is why the Exxo rollout recommends the same official
plugins rather than shipping a duplicate `exxo-lsp` plugin.

`CLAUDE.md` follows the same shape, one level simpler: `claude-sync`
concatenates `CLAUDE.md.shared` with an optional `CLAUDE.md.<account>`
fragment (plain text, not a jq merge) and copies the result into each
context's `CLAUDE.md` — copied, not symlinked, for the same reason as
settings.json: the file can be hand-edited in a context (or edited by a
Claude session), and a symlink would let that edit land in the repo silently
instead of surfacing as drift to promote deliberately. Unlike the settings
fragments, the account fragment is optional — `CLAUDE.md.shared` alone is the
baseline (the former `CLAUDE.md.personal` / `.exxo` text was folded into it
under scoped headings on 2026-11-21). This closes a gap where both contexts had independently
hand-duplicated copies of the same global instructions with no sync
mechanism at all (found and fixed 2026-08-18).

`scripts/claude-sync` takes exactly two forms: no argument (apply) and `--diff`
(report drift, change nothing). `-h`/`--help` prints the usage and exits 0; any
other argument prints the usage to stderr and exits 2 *without syncing* (before
this, an unrecognised flag such as `--help` fell through to a real sync).
`tests/claude-sync-args.sh` covers it.

A context-level `<context>/settings.local.json` is drift too: Claude Code reads
it as extra user-scope config, so it would let one context diverge from the
fragments. `claude-sync --diff` reports it as `settings.local.json: present (N
allow / N deny / N ask rules) — would be retired` (counts only, never rules),
and apply copies it to `settings.local.json.bak-<timestamp>`, removes it and
prints the promote hint. Promote anything worth keeping into
`settings.shared.json` / `settings.<account>.json`. (This is not the per-repo
`.claude/settings.local.json`, which holds permission approvals and is left
alone.) `tests/claude-sync-local-settings.sh` covers it.

MCP servers are the same shared+fragment family, but they are the one piece of
repo-managed config that is not a `settings.json` key at all: Claude Code keeps
user-scope servers in `<context>/.claude.json`, alongside login state and
per-project trust. So `mcp.shared.json` — plus an optional `mcp.<account>.json`,
same precedence as the settings fragments, account wins per server name — is
**merged** into that file's `.mcpServers` rather than copied over it. Managed
names win, hand-added servers are left untouched, and nothing else in
`.claude.json` is disturbed. That is what makes a server like `mantine` present
in every context by construction instead of by remembering to run `claude mcp
add` three times, which is exactly how the gap that motivated this arose:
`~/.claude-exxo-personal` had no MCP servers at all while `~/.claude-exxo`
carried four (added 2026-08-23).

Four properties of the merge, all deliberate:

- Credential-bearing servers stay **out** of the repo. Secrets are referenced,
  never written, and a JSON fragment has nowhere to reference a 1Password item
  from — so a token-bearing server (`notion`) is added by hand with
  `claude mcp add -s user` and merely preserved by the merge, never codified.
  `Sanity` moved to `mcp.shared.json` (2026-09-28) once it went OAuth-only:
  the tool now carries no `Authorization` header, so there's nothing left
  to reference — see "Deferred follow-ups" below.
- Both `--diff` and the apply path print server **names only, never values**.
  Both land in terminals and transcripts, and the live file holds real tokens.
- The write is skipped when it would be a no-op, refuses to run if the file's
  checksum moved between read and write, and swaps atomically in-directory. Any
  live session rewrites `.claude.json` continuously, and clobbering a token it
  has just persisted is recoverable from nowhere.
- Removal is not a merge operation. Dropping a server from the fragment stops
  managing it; it does not delete it from a context. Retire one with
  `claude mcp remove -s user <name>` under that `CLAUDE_CONFIG_DIR`.

Host-only servers — a daemon that exists on one machine, like the NVIDIA App's
`nvidia-app` endpoint on odin-win11 — live in `mcp.host.<hostname>.json` and are
applied by `scripts/claude-mcp-host` (called from `init`, safe to re-run,
`--diff` to preview), not by `claude-sync`. That host is the Windows side, which
has no `~/.claude-*` contexts and no jq, so the script goes through
`claude mcp add-json -s user` against whatever context the `claude` CLI would
use, skipping servers already current. Same rules: no credentials, names only,
removal by hand. `tests/claude-mcp-host.sh` covers it.

Managed preferences are the same merge applied to top-level `.claude.json`
keys. An optional `files/claude/prefs.shared.json` plus
`files/claude/prefs.<account>.json` (account wins per key, as for MCP) are
merged into `<context>/.claude.json` by `claude-sync`: `{}` is seeded if the
file is absent, the checksum is taken before the read and re-checked before the
swap, a no-op is skipped, and the swap is atomic in the same directory with the
mode preserved. Managed keys win; every other key is untouched. `--diff` lists
each managed key as `current`, `missing` or `differs`, key NAMES only, never
values. The fragment is the allow-list by construction: a key is touched only
if it is named there. Today `prefs.personal.json` (personal and reserve) and
`prefs.exxo.json` (exxo, exxo-personal and exxo-openrouter, which share the
exxo account fragment) exist; the latter holds only
`claudeInChromeDefaultEnabled`, so headless squad members get Claude in Chrome.

- **Qualifies:** user preferences and one-time dialog dismissals.
- **Never qualifies:** account or login state, oauth data, caches, counters,
  migration markers, paths, and `projects`.
- The `unpin*LaunchEffort` flags are there so a model's launch default effort
  cannot override the `effortLevel` pin.

Tests: `tests/claude-sync-prefs.sh`.

Skills follow the same split. `~/.claude-personal/skills` (and
`~/.claude-reserve/skills`: the choice keys on the fragment account, not the
context name) stays a whole-directory symlink to `files/claude/skills`. `~/.claude-exxo/skills` is
a real directory of per-skill symlinks maintained by `claude-sync`, built
from an allow list: a `shared_skills()` list in `scripts/claude-sync` names
the repo skills that are cross-account — currently `claude-workstation-setup`,
`worktree-closedown`, `dotfiles-repo`, `claude-repo-config`, `reauth`, `workstation-sync`, `workstation-setup`, `dev-disk-doctor`, `ux-designer`, `odin-power-check`, `satisfactory-mod-compat` and `session-context-move` — and only those are linked into exxo;
the repo skills left out are `run-with-secrets` (name collision) and `claude-machine-sync` (personal-only: it syncs Tim's own Macs). The allow-list replaced an
earlier exclusion list after `run-with-secrets` — homelab guidance (op-shim,
Ansible, zima/ragnar) — turned up alongside the `exxo-common` plugin's own
`run-with-secrets` (`agent/run` + `agent.env`) in the exxo context; both were
visible at once (verified 2026-08-18), which risked an Exxo session following
homelab credential guidance. In the Exxo context, the plugin's
`exxo-ops:run-with-secrets` is the only one. To make a repo skill
cross-account, add its name to `shared_skills()`.

Claude Code also writes into each context's skills dir itself: `synced/` is its
per-account cache of claude.ai account skills (the `anthropic-skills:*` set —
`manifest.json` plus a bucket dir, first seen 2026-09-27). In personal it lands
in `files/claude/skills/synced/` through the symlink and is gitignored; in the
curated contexts `claude-sync` skips it (`is_cc_managed()`) rather than
adopting it, which would have moved exxo account state into the repo. Account
skills are managed on claude.ai, never vendored here.

Subagent definitions take the same two shapes. `agents/<name>.md` holds the
dedicated agents (frontmatter `name`, `description`, `model`; the body is the
procedure, including the environment mechanics a fresh subagent context does
not inherit). `~/.claude-personal/agents` (and `~/.claude-reserve/agents`) is a
whole-directory symlink to `files/claude/agents`; the curated contexts get a real `agents/` directory of
per-file symlinks for the names in `shared_agents()` in `scripts/claude-sync`
— currently `git-pr-ops`, `sanity-cms` and the experimental `ux-designer`
(promoted to exxo 2026-11-05 at Tim's request). The six moved agents
(`implementer`, `reviewer`, `investigator`, `design-architect`,
`conformity-reviewer`, `notion-ops`) are `exxo-common:` plugin agents; their files were removed from this repo
(skills plan T9) and `claude-sync` prunes the links it made earlier. The four
`squad-*` skills are the `gaia` plugin's (`/gaia:member`, `/gaia:planner`,
`/gaia:leader`, `/gaia:debug-review`) and were removed the same way. A real file dropped into a curated
`agents/` dir is adopted into the repo as personal-only, same as skills.
Rationale and the measurement baseline:
`docs/superpowers/specs/2026-10-23-subagent-plugin-hygiene-design.md`;
re-measure with `scripts/claude-usage-scan --compare
docs/superpowers/specs/2026-10-23-usage-baseline.json`.

A shared PreToolUse hook (matcher `Agent`, `# claude-agent-model-guard` in
`settings.shared.json`) runs `scripts/claude-agent-model-guard`, which denies a
`general-purpose` launch (or one with no `subagent_type`) that names no
`model`: an omitted model inherits the orchestrator's own, which in a Fable
session means Fable. It is exempt when `CLAUDE_CODE_SUBAGENT_MODEL` is set (the
exxo-openrouter overlay pins every subagent that way) and fails open on any
error. Tests: `python3 -I tests/test_claude_agent_model_guard.py`.

A shared PreToolUse hook (matcher `Bash`, `# claude-bounded-watch-guard`) runs
`scripts/claude-bounded-watch-guard`: a `run_in_background` command that looks
like a wait (`--watch`, `until`/`while`/`sleep`, `gh run watch`, `gh pr checks`)
is denied unless it starts with `timeout`/`gtimeout` and at most 60 minutes, so
a finished subagent cannot be left "waiting on N shells". Foreground commands
and background non-waits (dev servers) pass. Hooks from settings run inside
subagents, so the deny reason (which also tells the agent to TaskStop its tasks
before reporting) reaches them. Claude Code has no `SubagentStop` view of an
agent's background shells, so the bound is the only mechanical reaper. Tests:
`bash tests/claude-bounded-watch-guard.sh`.

A second shared PreToolUse hook (matcher `Bash`, `# claude-pr-create-guard`)
runs `scripts/claude-pr-create-guard`, backing
`agent-conventions/branches-and-prs.md`: it denies `gh pr create` with a
`gaia/*` base or head and `git push` to a `gaia/*` ref. When the session's
GitHub user already has open `claude/*` PRs against the same base, it never
asks the operator (combining PRs is the agent's call, and an `ask` from a
subagent reached Tim as an approve/deny box): it allows a body carrying a
`Separate-PR: <one-sentence reason>` line, allows when the branch's changed
files overlap none of those PRs' files and they don't both touch a
`CHANGELOG.md` (any path), and otherwise denies with the overlap and the two
ways forward. `allow` is returned only for a Bash string that is that one plain
`gh pr create` (the literal word `gh`, no unquoted shell metacharacter or `#`,
no `$` or backtick). Decisions
go to `~/.local/state/claude-pr-guard/decisions.jsonl` (no command text).
Otherwise it is silent, and it fails open on any error, missing `gh` or timeout
(when only the overlap check fails, with a note to the agent). It lives in the user
settings, so only standalone sessions run it: builder-tier and broker-launched
Gaia sessions start with `--setting-sources project`. Tests:
`bash tests/claude-pr-create-guard.sh`.

Plugins that are off by default: `notion@claude-plugins-official` and
`vercel@claude-plugins-official` are set to `false` in `settings.shared.json`
(not deleted — the merged settings file is copied over the live one, and an
absent key leaves an installed marketplace plugin at its default, on). To use
one for a session, enable it with `/plugin`; the next `claude-sync` turns it
back off. That is the lazy-load pattern. Notion work in exxo goes through the
`claude_ai_Notion` account connector (and the `exxo-common:notion-ops` agent); the legacy
hand-added `notion` server is retired per context with `claude mcp remove -s
user notion`. `linear@claude-plugins-official` stays on: theparentedit
repo's `linear-tpe` skill calls the plugin's `mcp__plugin_linear_linear__*`
tools by name. Figma is not a Claude Code plugin here — it is the repo-managed
`figma` server in `mcp.shared.json` (Figma's own endpoint, tools
`mcp__figma__*`), present in every attended context; once it is signed in the
claude.ai Figma connector on the same URL drops out of the session.

Contexts are created by `scripts/claude-contexts`; the `claude`,
`claude-personal`, `claude-reserve`, `claude-exxo` and `claude-exxo-personal` shell wrappers
select them via `CLAUDE_CONFIG_DIR` (see `src/.config/fish/common.fish`,
`src/.zshrc`).

## Mantine

Mantine is the standard UI framework for Exxo frontends and moves fast enough
that answering from memory is wrong. The Mantine MCP server is registered for
every context through `mcp.shared.json` above. The upstream skills
(`mantine-form`, `mantine-combobox`, `mantine-custom-components`) and the
`mantine-docs` routing skill are no longer vendored here: the `exxo-mantine`
plugin (`exxo-mantine@exxo-skills`, enabled by `settings.shared.json`) is the one
copy, and `scripts/vendor-mantine` and `vendor/mantine.lock.json` are gone. The
personal context therefore has the MCP server but not the skills; enabling the
plugin there is a separate decision for Tim (not made here).

## The exxo-personal overlay context

`~/.claude-exxo-personal` (wrapper `claude-exxo-personal`, desktop
`claude-d-exxo-personal`) is the exxo context with only the login swapped to
the personal subscription — for when exxo quota is maxed out. It works
because auth is naturally the only per-dir state: credentials live in the
keychain keyed by a hash of `CLAUDE_CONFIG_DIR`, and `.claude.json`
(login/onboarding/per-project trust) is private to the dir. `claude-sync`
builds its `settings.json`/`CLAUDE.md`/skills from the **exxo** fragments
(the `CONTEXTS` mapping) and symlinks its durable state — `projects/`
(transcripts + auto-memory), `history.jsonl`, `plugins/`, `file-history`,
`plans`, `tasks`, `todos`, `paste-cache` — into `~/.claude-exxo`, so
`claude-exxo-personal --resume` continues the very session that ran out of
quota. First use needs a one-time `/login` with the personal account (and
one-time per-repo trust prompts).

Known limits: claude.ai-side features (MCP connectors, cloud sessions,
artifacts, ultrareview billing) follow the logged-in account, not the config
dir — Exxo-org-scoped connectors aren't reachable under the personal login,
so connector-heavy sessions belong on real exxo quota. Desktop session
pickers are per user-data dir; resume across the two profiles via the CLI.

## The reserve context

`~/.claude-reserve` (wrapper `claude-reserve`, desktop `claude-d-reserve`,
squad/kickoff account `reserve`) is a second personal Claude Max subscription
as its own first-class context. `claude-sync` builds it from the **personal**
fragments (`reserve:personal` in `CONTEXTS`) and gives it the same
whole-directory skills and agents symlinks as personal, plus the merged MCP
servers. Unlike `exxo-personal` there is no overlay: nothing is symlinked into
`~/.claude-personal`, so its transcripts, history, plugins, plans, tasks and
todos are its own and `--resume` does not cross between the two. That is
deliberate: no conflation of the subscriptions on the Anthropic backend side
(desktop/mobile apps); joining them up is the job of our tooling (the kickoff
`resume_group` for reserve is its own). First use needs a one-time `/login`
with the reserve account.

## Per-session environment is scrubbed (6 Dec 2026)

Claude Code exports variables describing *one running session* into every
command it runs: `CLAUDECODE`, `CLAUDE_CODE_ENTRYPOINT`,
`CLAUDE_CODE_CHILD_SESSION`, `CLAUDE_CODE_SESSION_ATTENDED`,
`CLAUDE_CODE_SESSION_ID`, `CLAUDE_CODE_MESSAGING_SOCKET`,
`CLAUDE_CODE_MESSAGING_TOKEN`, `CLAUDE_PID` and friends. A `claude` that inherits
them believes it is a headless child of the session that exported them: it
reports `sdk-cli`, is marked unattended and stops offering first-party
interactive tools (the Claude Design `claude-artifacts` tools among them), and
the other session's messaging token is exposed to it.

On 6 Dec 2026 a tmux server was (re)started at 07:09:57 UTC by a process
running inside a headless child session. tmux copied that environment into its
global environment, so every pane, and every `claude` launched in one, inherited
it. The fix is a scrub at each point the environment can cross:

- **One canonical list**: `src/.config/claude-kickoff/session-env.list`
  (stowed to `~/.config/claude-kickoff/`). Only per-session variables belong
  there; setting-like ones (`CLAUDE_CONFIG_DIR`, `CLAUDE_CODE_ENABLE_TODO_TOOLS`,
  `CLAUDE_REAUTH_TTL_HOURS`, `ENABLE_LSP_TOOL`) must not be added.
- **Wrappers** (`claude`, `claude-reserve`, `claude-exxo*`, `claude-default`; zsh
  in `src/.zshrc`, fish in `functions/__claude_ctx.fish`) and
  **`scripts/claude-kickoff`** (new and `--resume`) read that list and unset every
  name for the launched process only. A missing list is an error, never a launch
  with the leak (`CLAUDE_SESSION_ENV_LIST` overrides the path, for tests).
- **tmux**: `src/.tmux.conf` runs `set-environment -gu <name>` for each name as
  the server reads its config at start-up, so a server started from a polluted
  environment cleans its own global environment. `tests/claude-session-env.sh`
  keeps the config in step with the list.

Quick diagnosis: `tmux show-environment -g | grep CLAUDE_CODE_ENTRYPOINT`
printing `sdk-cli` means the server inherited a Claude session's environment.
Merging this does not clean a running server or running shells: clear the names
from the live global environment (`tmux set-environment -gu <name>`) and restart
the sessions started since.

## Changing model / effort — use the flags, not the slash commands

The baseline pins `model: opus` (the alias tracks the current Opus, 5.5 as of 2026-09-27; previously `fable`) and `effortLevel: medium` — the orchestrator tier; subagents get models per the CLAUDE.md.shared orchestrator/subagent policy. Both are *defaults
read at session start*, and there are two ways to change them for a session —
only one of which leaves the file alone:

| Do this | Effect |
|---|---|
| `claude --model opus --effort medium` | session only, **file untouched** |
| `/model` picker → `s` | session only, **file untouched** |
| `/model opus` typed directly | **writes** `model` as your new default |
| `/model` picker → `Enter` | **writes** `model` as your new default |
| `/effort medium` in an interactive session | **writes** `effortLevel` |

So: **prefer the launch flags, or `s` in the picker.** Nothing enforces this —
deliberately. If a default does get rewritten it shows up as a diff on this
file the next time you look, and is reverted like any other unwanted change.

Two caveats from the [docs](https://code.claude.com/docs/en/model-config):

- First run of Fable 5 / Opus 4.8 / 4.7 applies *that model's* default effort
  and holds it across sessions until you set one explicitly, which can override
  the pin. A non-interactive `/effort` can't release the hold — pass `--effort`
  at launch.
- `max` and `ultracode` cannot be persisted here at all; `effortLevel` doesn't
  accept `ultracode`, and `max` is session-only unless set through
  `CLAUDE_CODE_EFFORT_LEVEL`.

### Context windows per model

`modelSettings.<model>.autoCompactWindow` in the shared baseline sets the token
count at which a session auto-compacts: the full 1M for Opus and Fable (long
projects and orchestration), 200K for Sonnet and Haiku (bounded subagent work).
The large value has to be explicit: unset or `"auto"` compacts a 1M model at
about 400K. Keys are exact model versions, so a new model version falls back
to `auto` until it gets an entry here. The `--autocompact` flag and
`CLAUDE_CODE_AUTO_COMPACT_WINDOW` override it
([docs](https://code.claude.com/docs/en/model-config#set-the-auto-compact-window)).

## Re-auth before an unattended run: `scripts/claude-reauth`

One script checks every credential an unattended run leans on and, without
`--check`, walks through the missing interactive logins one at a time:
OrbStack/Docker (started if down), the `exxo-1p-cache` and `homelab-1p-cache`
containers (started, never stopped), the 1Password CLI, gcloud + ADC, gh, glab,
pulumi + ESC, az, and each context's MCP servers. It prints an
ok / needs-auth / failed / skipped table and exits 1 while anything still
needs auth; no tool's raw output reaches the terminal. The `reauth` skill
(shared to every context, `/reauth`) drives it, and the squad orchestrator
runs `--check` in its step 0. `tests/claude-reauth.sh` covers it with PATH
stubs.

- Which MCP servers count, per context, is `reauth-needed.toml` (names exactly
  as `claude mcp list` prints them). MCP OAuth does not need the TUI: `claude
  mcp login <name>` runs the browser flow from the CLI (HTTP/SSE servers and
  claude.ai connectors); `/mcp` in a session stays the fallback, and the
  script prints those steps grouped by context.
- Datadog is EU: `mcp.shared.json` adds a user-scope `datadog` server at
  `https://mcp.datadoghq.eu/v1/mcp` (Datadog's current endpoint;
  `/api/unstable/mcp-server/mcp` is deprecated), because the engineering
  plugin's `plugin:engineering:datadog` hard-codes the US site and its OAuth
  starts there. The plugin server is meant to be denied (`deniedMcpServers`
  in the settings fragments), so only the EU one is ever authed.
- `mcp.shared.json` also adds the user-scope `boards` server
  (`https://boards.exxo.tools/mcp`), the Exxo shared-whiteboard service's MCP
  endpoint, so a context's Claude Code can read and edit boards as the
  signed-in developer. It is shared across contexts (including personal
  and exxo-personal) because it is OAuth-only (AuthKit; invitation-only Exxo
  WorkOS org gates access), so the fragment holds no credential. After the next `claude-sync`, authenticate
  once per context: `/mcp` → `boards` → Authenticate (or `claude mcp login
  boards`); Claude Code then keeps and refreshes the token. The
  `whiteboard-illustrations` skill publishes through it.
- The secret caches have no warm command; a cached value's TTL is fixed when
  `agent-run` (or homelab's op shim) writes it. So the script only makes sure
  the containers are up and prints the `EXXO_SECRET_CACHE_TTL_SECONDS` /
  `HOMELAB_1P_CACHE_TTL_SECONDS` the run should start with (`--ttl-hours`,
  default 12).

## Read-only GCP access: `agent-tooling gcp-ro`

In the exxo context, Claude reads GCP through `agent-tooling gcp-ro -- <gcloud|bq ...>`
(agent-tooling 0.8.0+), which runs as the developer's per-person service account with a
private empty `CLOUDSDK_CONFIG`. Bare `gcloud` read verbs are no longer pre-approved, and
writes stay on the human's own login (plain `gcloud`, which prompts). The deny rules for
`gcloud secrets versions access` and `gcloud compute ssh` remain.

Each developer creates `~/.config/exxo/claude-sa.env` by hand (mode 0600) with one line,
substituting their own initials for `<ini>`:

    CLAUDE_GCP_SA_KEY=esc:exxo/exxo-root/dev-<ini>:claude.gcpSaKey

There is deliberately no default or placeholder file: with it missing, `gcp-ro` fails
loudly. Readiness check (also in the `workstation-setup` skill):
`agent-tooling gcp-ro -- gcloud projects list --format='value(projectId)' --limit=1`.
Rollout: EXX-279.

## What is NOT in this file

Permission approvals ("yes, don't ask again") are **per repository**, not
per account: Claude Code writes them to `.claude/settings.local.json` at the
git repository root. Outside a repository it writes them in the directory the
session started from. claude-sync never touches them; `claude-config-audit
--fix-local` prunes them on request (dangerous, already-covered and junk
entries, with a `.bak`).

## Deferred follow-ups

- **claude.ai account settings are clickops (backlogged 2026-10-30, [#238](https://github.com/tim-codes/dotfiles/issues/238)).** Checked
  against current Anthropic docs: these settings have no CLI, settings.json key,
  consumer API or export, so they are web-UI only:
  - profile and About-me text;
  - capabilities, memory, privacy and notifications;
  - the Claude Code page: branch prefix, auto PRs, session classification;
  - connector OAuth and skill upload.

  Mirroring them between the personal and reserve accounts on 2026-10-30 took
  two browser-driving sessions. Recommended options:
  1. **Desired-state file + a `claude-ai-account-sync` skill.** The file records
     the target values: the About-me text (rewrite it; the 2026-10-30 review
     found it dated) and the toggles every personal-side account should have.
     The skill drives Claude-in-Chrome per account: read, diff against the
     file, apply on approval.
     Keep the file in a PRIVATE repo (homelab, say), not dotfiles, which is
     public. Today's run also found account emails in dotfiles'
     `src/.config/squad/config.toml`; move those out too.
     Tracked on the squad side too: Exxo-Labs/gaia `docs/backlog.md`,
     "Decoupling from dotfiles" (account emails in the public config).
  2. **Pin the few local controls that exist.** `syncClaudeAiSkills` /
     `syncClaudeAiPlugins` (pull account skills and plugins into Claude Code)
     in the settings fragments. `disableClaudeAiConnectors: true` in the
     `exxo-openrouter` overlay, so claude.ai connectors never reach overlay workers.
     Claude Code's own `theme`/`viewMode`/`claudeInChromeDefaultEnabled` are
     already managed (`prefs.personal.json`). They do not sync to claude.ai.
  3. **Account hygiene from the same review, done by hand:**
     - prune the 57 sessions and the stale trusted devices, and consider
       "require trusted devices";
     - repoint the claude.ai custom Datadog connector to `/v1/mcp`;
     - reconnect Figma;
     - set a Claude-in-Chrome default site policy;
     - review the "Tim's Individual Org" API org created on 2026-10-30.

- The deny floor makes any Bash command whose text contains `--reveal`,
  `--show-secrets` or ` op read` unrunnable — including a `grep` for those
  strings. Accepted trade-off (Grep/Write tools still work); revisit if it
  bites a recurring task, with a narrower floor entry rather than an allow
  (noted 2026-10-23).
- ([#239](https://github.com/tim-codes/dotfiles/issues/239)) `claude-config-audit`'s mutating-recipe and research-domain checks are
  name/pattern heuristics (`deploy|revoke|destroy|reset|restore|env-set|-prod`,
  writes to `.env`). A recipe that mutates
  under an innocuous name (h2gc-portal's `e2e-auth-state`) is not caught —
  extend the patterns when one turns up rather than trusting a clean run
  as proof (noted 2026-10-23).
- ([#239](https://github.com/tim-codes/dotfiles/issues/239)) The audit's skill-link duplicate check knows the exxo-mantine plugin's
  `mantine-*` names by prefix, not by reading the plugin snapshot; another
  plugin that ships a skill also linked in a repo would go unflagged
  (noted 2026-10-23).

- No context carries a hand-added MCP server any more (checked 2026-10-30).
  The three that were hand-added once all turned out to be credential-free and
  moved into `mcp.shared.json` on 2026-10-30, after the reserve context was
  found without them. They were `playwright`, a stdio server (`playwright-mcp`,
  from `scripts/pnpm-globals`), and `workos` and `vercel`
  (`https://mcp.vercel.com`), which are OAuth-only HTTP and so need a
  per-context login. The separate `vercel@claude-plugins-official` plugin
  stays `false`. `exxo-openrouter` denies all three in its overlay: the
  unattended overlay workers get no browser automation and cannot complete an
  OAuth login. The legacy user-scope `notion` server is retired everywhere.
  Notion reaches a context through the claude.ai `Notion` connector, which
  follows the logged-in account rather than these fragments. A
  credential-bearing server is still added by hand with `claude mcp add -s
  user`, never codified (noted 2026-08-23, revised 2026-10-30).
- superpowers (`superpowers@claude-plugins-official`) is enabled in
  `settings.shared.json` for every context, and the `exxo-openrouter` overlay
  sets it to `false`. Its SessionStart hook makes every session invoke process
  skills before responding, and some of those (such as brainstorming) ask
  clarifying questions and wait for approval. An unattended overlay worker cannot
  answer them, and would also pay OpenRouter rates for the injected text
  (decided 2026-10-30).
- The `notion` entry holds a plaintext bearer token in each context's
  `.claude.json` (`env.NOTION_TOKEN`). Nothing here can fix that — a
  user-scope MCP server has no reference-at-invocation form, which is
  precisely why it is hand-added rather than codified, and the file never
  enters a repo. But it is host state outside this repo's reach and a
  standing exposure worth recording rather than rediscovering: anything that
  can read `$HOME` can read the token, and rotation is the only mitigation
  available (noted 2026-08-23).

(Resolved 2026-09-28: `mcp.sanity.io` went OAuth-only for Claude Code — no
more `Authorization` header/token — so `Sanity` moved from a hand-added,
per-context server to `files/claude/mcp.shared.json`. It now reaches every
context, including `exxo-personal`, on the next `claude-sync`. OAuth tokens
are still stored per context (in that context's credential store, not
`.claude.json`), so account segregation is unaffected — an exxo Sanity login
does not leak into personal or vice versa. Also found: the Sanity CLI's own
`sanity mcp configure` (v8.x) hard-codes `~/.claude.json` and ignores
`CLAUDE_CONFIG_DIR`, so it only ever touches the legacy default context —
don't use it to add/reconfigure the server; edit the fragment instead.)

(Resolved 2026-08-18: [Exxo-Labs/skills#4](https://github.com/Exxo-Labs/skills/pull/4)
merged — the plugin's `purge-esc-cache` is now `purge-secret-cache`, plugin
updated to the post-merge snapshot and re-checked; nothing here referenced
the old name.)

(Resolved 2026-08-18: the `exxo-skills` marketplace was repointed from the
local checkout to `git@github.com:Exxo-Labs/skills.git` after
[Exxo-Labs/skills#2](https://github.com/Exxo-Labs/skills/pull/2) merged —
SSH, not HTTPS, because Claude Code's background plugin refresh disables git
credential helpers and HTTPS fails on private repos. Changing a marketplace's
source in `settings.exxo.json` is not enough for an already-registered
context: `claude plugin marketplace remove exxo-skills` + `add <git-url>` +
`claude plugin install exxo-common@exxo-skills` under the exxo
CLAUDE_CONFIG_DIR re-registers it.)
