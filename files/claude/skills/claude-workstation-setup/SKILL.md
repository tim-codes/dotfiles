---
name: claude-workstation-setup
description: Full disclosure of how Claude Code is set up on Tim's workstations — per-account contexts (personal, reserve, exxo, exxo-personal, and the exxo-openrouter (OpenRouter/DeepSeek) context), OpenRouter worker setup, shell wrappers, settings/CLAUDE.md fragment merge (incl. the global permission allow set and deny floor), the repo-config audit hook, repo-managed MCP servers, the two skill-delivery paths (including vendored upstream skills), and where approvals/memory live. Use when asked how the Claude setup/context segregation works, when changing any part of it (claude-sync, settings/CLAUDE.md/MCP fragments, skills, plugins), or when a session behaves as if it's in the wrong account, or when adding/updating a global (cross-session) instruction.
---

# How Claude Code is set up on these workstations

This skill is the durable, cross-account description of the setup. It is
delivered to every context by design, so a work session may name personal
homelab facts (op-shim, zima/ragnar) — that is meta-information about the
segregation, deliberate, and fine on Tim's own machines. Authoritative
sources: `scripts/claude-sync` and `files/claude/README.md` in the dotfiles
repo — prefer reading those before modifying anything they govern.

## Contexts: one per account, selected by CLAUDE_CONFIG_DIR

- `~/.claude-personal` — personal account. Bare `claude` (zsh/fish wrapper)
  pins it; desktop alias `claude-d-personal`.
- `~/.claude-reserve` — a second personal Claude Max subscription as its own
  context. `claude-reserve` pins it (fish and zsh); desktop alias
  `claude-d-reserve` (own user-data dir `Claude-Reserve`). claude-sync builds
  it from the PERSONAL fragments (`reserve:personal` in `CONTEXTS`:
  settings.personal.json, CLAUDE.md.personal, mcp merge) and gives it the same
  whole-directory skills and agents symlinks as personal, so it sees every
  personal skill and agent. It is fully separate otherwise — see "What is
  deliberately NOT shared" below. The squad/kickoff account label is
  `reserve`, with its own `resume_group`.
- `~/.claude-exxo` — work (Exxo) account. `claude-exxo` pins it; desktop
  alias `claude-d-exxo`.
- `~/.claude-exxo-personal` — OVERLAY, not a third account: the exxo context
  with only the login swapped to the personal subscription, for when exxo
  quota is maxed out. `claude-exxo-personal` pins it; desktop alias
  `claude-d-exxo-personal`. claude-sync builds its settings/CLAUDE.md/skills
  from the SAME exxo fragments (via its `CONTEXTS` name:fragment mapping) and
  symlinks the durable state — `projects/` (transcripts + auto-memory),
  `history.jsonl`, `plugins/`, `file-history`, `plans`, `tasks`, `todos`,
  `paste-cache` — into `~/.claude-exxo`, so `claude-exxo-personal --resume`
  continues the very session that hit the quota wall. Only auth is separate
  (keychain credential keyed by a hash of CLAUDE_CONFIG_DIR, plus the
  per-dir `.claude.json`); first use needs a one-time personal `/login` and
  re-answers per-repo trust prompts. Caveats: claude.ai-side features
  (MCP connectors, cloud sessions, artifacts, ultrareview billing) follow
  the logged-in ACCOUNT, so Exxo-org connectors aren't reachable here —
  connector-heavy sessions stay on real exxo quota; desktop session pickers
  are per user-data dir, so resume across the two profiles via the CLI.
  Never hand-create real files inside this context where a symlink belongs —
  claude-sync warns and leaves them, orphaning that history from exxo.
- `~/.claude-exxo-openrouter` — FOURTH context, a worker sandbox: the exxo
  fragments plus `settings.overlay.exxo-openrouter.json`, running Claude Code
  against OpenRouter (model `deepseek/deepseek-v4.1-flash-1017`) instead of an Anthropic
  subscription. Built for unattended or batch jobs; it is not a way to reach
  Exxo's connectors. Unlike `exxo-personal` it shares almost nothing (see
  "Sharing" below) and carries extra guard rails (see "The OpenRouter
  overlay"). `claude-sync` builds it via `exxo-openrouter:exxo` in `CONTEXTS`
  and `scripts/claude-contexts` creates the directory. Run `claude-sync` ONLY
  from the primary checkout (`~/dev/dotfiles`): a sync run from a worktree
  would deploy that branch's fragments to every live context, and the
  deployed hook commands reference the primary checkout's scripts.

The legacy default context (`~/.claude` plus the home-level `~/.claude.json`)
is EXPECTED to exist alongside the dedicated ones — launchers that don't
carry the env pin (Cowork-style sessions, tools shelling out to `claude`)
legitimately use it. Note `.claude.json` never follows CLAUDE_CONFIG_DIR: a
pinned run writes `<context>/.claude.json` and leaves the home-level file
untouched. The dedicated contexts simply ignore the default one — its
presence is not an error signal, and nothing here syncs into it.
`claude-default` / `claude-d-default` are the wrappers for using it
deliberately. (The desktop aliases pass `--env CLAUDE_CONFIG_DIR=...`
because LaunchServices does not inherit shell env.)

`~/claude` is a WORKSPACE, not config: wrappers auto-cd into it when
launched from `~` or a context dir. Contexts are created by
`scripts/claude-contexts`; wrappers live in dotfiles `src/.zshrc` and
`src/.config/fish/`.

## Settings: shared + per-account fragments, merged by claude-sync

`scripts/claude-sync` builds each context's `settings.json` from
`files/claude/settings.shared.json` deep-merged with
`settings.<account>.json` (jq `'.[0] * .[1]'`, account fragment wins, nested
objects like `enabledPlugins` merge key-wise), then COPIES the result in —
never symlinks, because Claude Code writes through settings.json constantly
and a symlink kept the repo dirty. Drift is backed up to
`settings.json.bak-<ts>` and promoted by hand; `claude-sync --diff` shows it.

Consequence: never hand-edit `~/.claude-*/settings.json` for anything meant
to last — it reverts on the next sync. Put it in the right fragment instead.
Contexts are at parity (Tim, 2026-11-21): `exxo-mantine`, the Exxo cloud grants,
CLAUDE.md, MCP and skills are the same in personal, reserve, exxo and
exxo-personal; only account-bound things (logins, claude.ai connectors, the
exxo-openrouter overlay) differ. The
exxo-skills marketplace and `exxo-common` are in `settings.shared.json`, so
every context has them (Tim's decision, 2026-11-03, superseding ENG-20).
The one carve-out is OAuth-only MCP servers (`datadog`, `boards`, `workos`, `vercel`):
they hold no credential and access is gated by the provider's own login, so
they live in `mcp.shared.json` and reach every context, as does the stdio
`playwright` (MCP parity, including the per-project disabled-flag reset: see
"MCP parity across the attended contexts" below). `exxo-openrouter` denies all five via `deniedMcpServers` in its
overlay: workers cannot authenticate, and get no browser automation. The same
overlay sets `superpowers@claude-plugins-official` to `false`, because its
process skills stop and ask the user questions, which an unattended overlay worker
cannot answer (2026-10-30).

**Interim grants (Tim, 2026-11-20; to be refactored in his planned holistic permissions review):**
`settings.shared.json` also allows `gh pr create`, `ready`, `edit`, `merge`, `comment` and
`update-branch`, and the whole claude.ai Notion connector (`mcp__claude_ai_Notion`), in every
context. Notion's `notion-delete-pages` and `notion-delete-databases` are in `ask`. The
deny overlays still win: the OpenRouter worker cannot `gh pr merge`. This departs from "the shared allow set is
read-only" on purpose; do not treat it as the settled design.

One exception to "account fragment wins": the permission rule arrays
(`permissions.allow`/`deny`/`ask`) are CONCATENATED across the two fragments
(shared first, duplicates dropped — `SETTINGS_MERGE` in claude-sync), because
jq's `*` replaces arrays and the exxo grants would otherwise wipe the shared
set. That is where the global permissions live (added 2026-10-23):
`settings.shared.json` carries the read-only allow set (git/gh read
subcommands, `just --list`, `WebSearch`, `WebFetch`,
`mcp__ide__getDiagnostics`; `WebFetch` is allowed whole (1 Jan 2027: auto mode
does not decide for a subagent in don't-ask mode, which refused a redirected
documentation host), so there are no per-domain `WebFetch` allows, and
`claude-config-audit` flags any that reappear in a repo's
`settings.local.json`) and the **deny floor** (`op read`, `--reveal`,
`--show-secrets`, `pulumi`/`esc env open`, `gcloud secrets versions access`,
each also as `* <cmd>` so a later segment matches; `Read` of `.claude.json`
and `.credentials.json`); the same fragment holds the Exxo read-only cloud
grants (in every context) (`gcloud * list/describe`, `pulumi preview/whoami/stack ls/stack
output`, `agent-tooling:*`). Deny is evaluated before allow across every
scope, so no repo file can loosen the floor. Repos keep only repo-specific
grants — the conventions are the `claude-repo-config` skill.
`tests/claude-sync-permissions.sh` checks the merge.

### The OpenRouter overlay (`exxo-openrouter`)

`files/claude/settings.overlay.exxo-openrouter.json` is a third layer on top
of `shared * exxo`, applied only to this context (naming: `settings.overlay.
<name>.json`, keyed by context name, not account fragment). It carries:

- **env**: `ANTHROPIC_BASE_URL` (OpenRouter), an EMPTY `ANTHROPIC_API_KEY`
  (so no Anthropic credential is ever used), every tier variable
  (`ANTHROPIC_DEFAULT_{OPUS,SONNET,HAIKU,FABLE}_MODEL`) and
  `CLAUDE_CODE_SUBAGENT_MODEL` all set to `deepseek/deepseek-v4.1-flash-1017@preset/tim-ds`
  (a dated snapshot pinned through an OpenRouter preset named tim-ds, created
  in the OpenRouter UI: provider order DeepInfra (fp8) then Cloudflare,
  fallbacks on; DeepSeek first-party is blocked by the account's training
  guardrail and never serves; the alias `~deepseek/deepseek-flash-latest` is not used
  because it drifts; this replaced the Kimi K3 trial, whose saving was not
  worth it), `CLAUDE_CODE_MAX_CONTEXT_TOKENS=1048576` (Claude Code does not
  recognise the id, so without it assumes 200k and compacts there; the
  preset model has a 1M window; model-config docs, "Correct the window for a
  gateway or custom model ID"), and `ENABLE_TOOL_SEARCH=false`. The `claude-exxo-*`, `claude` and `claude-default` wrappers unset these
  variables (and `ANTHROPIC_AUTH_TOKEN`) for any non-openrouter launch, so a
  nested launch from a overlay session cannot inherit the OpenRouter backend. One
  session has one backend, hence the
  subagent-model exception to the global "unset" rule in `CLAUDE.md.shared`.
- **Per-session env scrub (6 Dec 2026)**: Claude Code exports variables that
  describe one running session (`CLAUDECODE`, `CLAUDE_CODE_ENTRYPOINT`,
  `CLAUDE_CODE_CHILD_SESSION`, the messaging socket and token, ...) into every
  command it runs. A tmux server started from inside a headless child session
  copied them into its global environment, so interactive sessions inherited
  `sdk-cli` and the child flag, lost first-party interactive tools and exposed
  another session's token. Every `claude*` wrapper and `claude-kickoff` now
  unsets the names in `src/.config/claude-kickoff/session-env.list` (the one
  canonical list), and `.tmux.conf` removes them from the tmux global
  environment at start-up. Diagnosis: `tmux show-environment -g | grep
  CLAUDE_CODE_ENTRYPOINT` printing `sdk-cli`. Detail in `files/claude/README.md`.
- **Key helper**: `apiKeyHelper` runs `scripts/claude-openrouter-key`, which
  reads the local file `~/keys/openrouter.key` (file mode 0600, directory
  0700) and refuses missing, empty, unreadable and symlinked files, loose modes and
  malformed content. Failures are
  logged, with reasons only, to
  `~/.local/state/claude-openrouter/keyhelper.jsonl`. There is deliberately no
  1Password or `agent/run` path, and no key literal in the repo. Backlog (#240):
  revisit key storage (Keychain or 1Password).
- **Worker deny rules**: no `gh pr merge`, default-branch pushes, `agent/run`,
  `esc`, `pulumi up`, `pulumi env open`, `op`, nor reads of `~/keys`. They are
  concatenated onto the exxo deny set; the allow set is exactly exxo's.
- **PreToolUse guard** `scripts/claude-openrouter-guard`: allows only fully
  resolved commands: it blocks risk-mentioning commands it cannot fully
  resolve, plus merges, default-branch pushes and workflow triggers. Its
  `guard.jsonl` log records blocks and allowed pushes (rule, target, form; no
  command text). The overlay's hook command fails closed: if the interpreter
  cannot launch (exit 126/127, e.g. `python3` missing) it emits the deny
  decision itself.

`SETTINGS_MERGE` in `claude-sync` now also concatenates hook arrays per event
(shared hooks first, the overlay's after), so the guard adds to the shared
hooks instead of replacing them. Other contexts'
hooks are unchanged. `tests/claude-sync-openrouter.sh` covers all of this
against a throwaway repo copy and fake `$HOME`.

Known limits: deny rules are text-matched, so they can be dodged; the guard's
residual gaps are scripts, Makefiles and git hooks, scripts authored with the
Write tool, and obfuscated command names; behaviour under
`bypassPermissions` is unverified (smoke test). Job branches must avoid
"main" and "master" in their names or the push rules block them.

DeepSeek facts: the model id is `deepseek/deepseek-v4.1-flash-1017`, pinned
through the preset as `@preset/tim-ds`. Pricing and context length are per
provider on OpenRouter; see the OpenRouter model page. The preset pins the
provider order (DeepInfra fp8, then Cloudflare; the preset is the source of
truth, edited in the OpenRouter UI). Model ids carry no `[1m]` suffix (ruling
R-C7), and a smoke row tests that. What the metered route means inside the
squad (account, share, budget, key file) is Exxo-Labs/gaia
`docs/metered-accounts.md`; the routing rationale and measurements are its
ADR `docs/adr/2026-11-10-metered-deepseek-routing.md`.

### Builder lane permissions (`claude-kickoff`)

`scripts/claude-kickoff` launches a builder lane (frontmatter `role` set, or a
`/gaia:planner` body; `tier: attended` opts out) with the Gaia role fragment:
`--setting-sources project --settings "$(squad roles render --kind K ...)"`
plus `--append-system-prompt-file <roles_dir>/builder-instructions.md` and
`--permission-mode auto`. A render failure or missing `squad` exits 6. The old
`settings.member-deny.json` and the broker's `member_settings` overlay are
retired; `claude-config-audit --roles <dir>` checks the fragments' deny floor
(`tests/squad-roles-floor.sh`). Design and rationale: the permissions
tier split spec in Exxo-Labs/gaia. `tests/claude-kickoff-role.sh` covers it.

## Repo config: conventions skill, audit script, SessionStart hook

Three artefacts keep every repo's own Claude config in line with the global
layer (added 2026-10-23, after a survey found `just:*`/`git:*` local grants,
a blanket-trusted `agent/Justfile` with prod-mutating recipes, and 16 repos
restating global CLAUDE.md blocks):

- `files/claude/skills/claude-repo-config/` — the conventions (global vs
  committed vs local settings, deny floor, `agent/Justfile` read-only
  invariant and `ops.Justfile`, CLAUDE.md ≤300 lines with no restated
  globals) and the fix procedures. Shared to every context.
- `scripts/claude-config-audit` — stdlib Python check over one repo
  (`--repo`, default cwd) or the estate (`--estate`, roots default `~/dev`,
  skipping worktrees, `picnic` and repos idle >30 days unless `--all`);
  `--json`, `--explain`, `--fix-local` (writes `settings.local.json.bak`).
  It reads the allow set, floor and global headings from the fragments here,
  so it cannot disagree with what claude-sync deploys. Tests:
  `tests/test_claude_config_audit.py`.
- A `SessionStart` hook in `settings.shared.json` (matcher
  `startup|resume`, marker `# claude-config-audit`) runs it with `--quiet
  --hook` against `$CLAUDE_PROJECT_DIR`: silent when clean or not a git repo,
  otherwise a one-line `systemMessage` plus the findings as context. It
  always exits 0 and runs in ~0.1s. The hook references the script by its
  primary-checkout path (`$HOME/dev/dotfiles/scripts/…`), like the other
  dotfiles hooks, so it tracks `main`.

### Scratch persistence

Session scratch is kept off the OS tmp dir (added 7 Nov 2026, after work
pauses lost files from `/tmp`). Durable root `~/scratch/claude/<project-slug>/<session-id>/`
mirrors Claude Code's `/private/tmp/claude-<uid>/<slug>/<session>/scratchpad`:

- `scripts/claude-scratch-persist` is a `SessionStart` hook (`startup|resume`,
  marker `# claude-scratch-persist`) that migrates any existing tmp scratchpad
  into the durable dir and leaves a symlink (or creates the symlink when the
  scratchpad does not exist yet); a foreign symlink is never touched. The `Stop`
  hook (same script, `stop`) copies a still-real tmp scratchpad as a fallback and
  mirrors `<cwd>/.superpowers/sdd` to `<session>/sdd/`. It logs one line per
  run to `~/.local/state/claude-scratch/persist.log`, prints nothing and always
  exits 0. Like the audit hook it is referenced by its primary-checkout path.
- `scripts/claude-scratch-gc` lists sessions with age and size and deletes
  unpinned ones older than `--older-than <days>` (default 30) only with
  `--apply` (dry run by default; `.pin` in a session dir pins it). Nothing
  schedules it. The global rule is in CLAUDE.md ("Scratch files are persisted,
  never trusted to /tmp").
- Tests: `tests/claude-scratch-persist.sh` (fake HOME and tmp root via
  `CLAUDE_SCRATCH_TMP_ROOT`, `CLAUDE_SCRATCH_ROOT`).

## Global instructions (CLAUDE.md): shared baseline + optional per-account fragment

Same shape as settings, one level simpler. `claude-sync` concatenates
`files/claude/CLAUDE.md.shared` with an optional `files/claude/CLAUDE.md.<account>`
fragment (plain text append, not a jq merge — there's nothing to deep-merge)
and copies the result to `<context>/CLAUDE.md`, copied not symlinked, same
reasoning as settings.json (the file gets hand-edited in place sometimes,
and a symlink would let that land in the repo silently instead of showing up
as drift). Unlike settings, the account fragment is optional: most global
instructions are expected to stay shared, so `CLAUDE.md.shared` carries it all
(the old per-account fragments were folded in on 2026-11-21); a fragment
returns only if a genuinely account-bound instruction appears.

**Procedure for adding or updating a global instruction:** never write
directly to `~/.claude-personal/CLAUDE.md` or `~/.claude-exxo/CLAUDE.md` —
that's exactly the hand-duplication that created the gap this section fixes
(found 2026-08-18: both contexts had independently hand-copied CLAUDE.md
content with no sync mechanism between them at all). Instead:
1. Decide scope — applies to both accounts (the common case) → edit
   `files/claude/CLAUDE.md.shared`; everything goes there, scoped by heading (an account-bound one → a new
   `CLAUDE.md.<account>`).
2. Run `scripts/claude-sync` (or `--diff` first to preview).
3. If a context's `CLAUDE.md` had unmanaged edits, they're backed up to
   `CLAUDE.md.bak-<ts>` before being overwritten — check that backup for
   anything worth promoting into a fragment, same as settings.json drift.

This is also the fix to reach for if an agent (or you) is asked to "record
an instruction so it applies everywhere" — that request means "edit the
repo fragment and sync," not "write the same text into each context file."

## MCP servers: merged into .claude.json, not copied

The third managed artefact, and the one that is not a `settings.json` key.
Claude Code keeps user-scope MCP servers in `<context>/.claude.json`, alongside
login state and per-project trust, so claude-sync MERGES
`files/claude/mcp.shared.json` (plus an optional `mcp.<account>.json`, same
account-wins precedence as the settings fragments) into that file's
`.mcpServers` rather than copying over it. Managed names win, hand-added
servers are preserved, and nothing else in `.claude.json` is disturbed. The
write is skipped when it would be a no-op, refuses to run if the file moved
between read and write, and swaps atomically in-directory — any live session
rewrites `.claude.json` continuously, and clobbering a token it has just
persisted is recoverable from nowhere.

Servers carrying a credential stay out of the repo: a JSON fragment has nowhere
to reference a 1Password item from, so a token-bearing server is added by hand
with `claude mcp add -s user` and merely preserved by the merge, never
codified. For the same reason both `claude-sync --diff` and the apply path
print server NAMES and never values — both land in terminals and transcripts
while the live file holds real tokens. Don't route around that by dumping
`.claude.json` to inspect a server.

**Procedure, same shape as settings and CLAUDE.md:** never hand-add a
credential-free server with `claude mcp add` and consider it done — it lands in
one context and the other two silently never get it. Put it in
`files/claude/mcp.shared.json` (or `mcp.<account>.json` when it genuinely
belongs to one account — an OAuth-only server does not, whatever it fronts) and run `claude-sync`. Removal is deliberately NOT a
merge operation: deleting a server from the fragment only stops managing it, it
does not remove it from any context — retire one with `claude mcp remove -s
user <name>` under that CLAUDE_CONFIG_DIR.

The gap this closed (added 2026-08-23): every context had been populated by
hand, three times over, and `~/.claude-exxo-personal` was missed entirely — it
carried no MCP servers at all while `~/.claude-exxo` had four.

### MCP parity across the attended contexts

The rule (Tim, 2026-11-22: "config parity between personal/exxo/reserve
contexts ... so that we can use them fully interchangeably to balance quota
availability"): personal, reserve, exxo and exxo-personal expose the same
repo-managed servers, and any of them can take any work. `exxo-openrouter` is
outside it and keeps its own denies.

- **Disabled-flag reset.** The `/mcp` toggle records a per-project switch-off in
  that context's `.claude.json` (`projects.<path>.disabledMcpServers`), which
  breaks parity for one project in one context without any other sign (seen
  2026-11-22: six managed servers "Disabled for this project" in reserve for
  `~/claude`). A plain `claude-sync` removes the MANAGED names (the keys of the
  merged MCP fragment) from every such list in the four parity contexts and
  prints one line per context with the project count and the names. Connector
  entries (`claude.ai Slack`), plugin and hand-added names, and every other key
  are left alone; same checksum, no-op skip and atomic swap as the merge, plus a
  mode-preserving `.claude.json.bak-<ts>` before the write. Consequence: a
  deliberate per-project switch-off of a managed server is undone by the next
  sync. To keep one off, deny it in a settings fragment (`deniedMcpServers`,
  as the exxo-openrouter overlay does) rather than with the toggle.
- **`claude-sync --check`** is the read-only parity probe: per parity context it
  lists managed servers missing or differing from the fragment and managed
  names in any per-project disabled list (names and counts only, never a path
  or value), and exits 1 on drift. `workstation-setup` runs it next to `--diff`.
- **Managed server over connector.** In the CLI, prefer the repo-managed server
  or plugin wherever one exists: `figma` (Figma's own endpoint,
  `mcp.figma.com/mcp`) over the claude.ai Figma connector, `datadog` (EU site)
  over claude.ai Datadog, the `linear` plugin over claude.ai Linear. A
  configured server on the same URL takes precedence, so once `figma` is
  signed in the `claude.ai Figma` connector drops out of `claude mcp list`
  (confirmed 2026-11-22 in personal and exxo). Connectors remain only where no
  managed server exists (Notion, Slack) and for web and mobile use. Notion and
  Slack are deliberately not added to `mcp.shared.json`: Gaia builders must not
  carry them (Notion is heavy; builders do not use Slack).
- **Exxo-only carve-out.** `claude.ai Microsoft 365` is tied to the Exxo tenant
  and required in exxo only; m365 stays exxo-only in the kickoff contexts file.
  Notion and Slack connectors are required in personal, reserve and exxo
  (`reauth-needed.toml`); exxo-personal requires none.
- **Cost.** More servers per context costs little up front: tool search defers
  MCP tool definitions until a tool is searched for. Measure, don't assume: run
  `/context` in a session before and after a change and compare the MCP line.

## Skills reach a context by exactly two paths

1. **Dotfiles skills** (`files/claude/skills/`, this skill included):
   the personal-account contexts (`personal` and `reserve`, chosen by fragment
   account, not context name) get a whole-directory symlink
   (`~/.claude-personal/skills` IS the repo dir — author a skill in place and
   it lands in git). exxo gets a
   REAL directory of per-skill symlinks curated by claude-sync against an
   allow list: only repo skills named in `shared_skills()` in
   `scripts/claude-sync` get linked in (currently `claude-workstation-setup`,
   `worktree-closedown`, `dotfiles-repo`, `claude-repo-config`, `reauth`, `workstation-sync`,
   `workstation-setup`, `dev-disk-doctor`, `ux-designer`). Every other repo skill is
   left out only for a name collision (today `run-with-secrets`); new skills
   are added to `shared_skills()` (parity).
   Authoring asymmetry (verified against claude-sync): author new skills in
   the personal context or the repo directly. A real directory created under
   `~/.claude-exxo/skills/` works for sessions only until the next
   claude-sync, which ADOPTS it into `files/claude/skills/` — safely in git,
   but not in `shared_skills()`, so it vanishes from the exxo context until promoted
   via `shared_skills()`. (A name the repo already has is warned about and
   left in place.) Org content belongs in the Exxo-Labs/skills repo instead.
2. **Plugins** via marketplaces declared in the settings fragments: every
   context enables `exxo-common@exxo-skills` (org skills: secret handling, CI
   runner targeting, design workflow); every context also enables `exxo-mantine`. The marketplace source is the SSH remote
   `git@github.com:Exxo-Labs/skills.git` — SSH, not HTTPS, because the
   background plugin refresh disables git credential helpers and HTTPS fails
   on private repos. Plugin installs are SNAPSHOTS pinned to a commit SHA,
   not live reads: authoring in the skills repo reaches exxo only after the
   change lands on main and `claude plugin update exxo-common@exxo-skills`
   runs under each CLAUDE_CONFIG_DIR (restart the session to apply).
   Personal and reserve need `claude plugin install exxo-common@exxo-skills`
   once under their own CLAUDE_CONFIG_DIR.
   Changing a marketplace's source in settings does not re-source an
   already-registered context — that takes `plugin marketplace remove` +
   `add`, then `plugin install`.

The allow-list replaced an earlier exclusion list, which failed open: every
new personal skill had to remember to opt itself out of the exxo context.
The motivating case was `run-with-secrets`: the repo's copy is homelab
guidance (op-shim, Ansible, zima/ragnar) and the exxo-common plugin ships its
own Exxo `run-with-secrets` (agent/run + agent.env). Verified 2026-08-18:
without an exclusion, BOTH loaded at once in the exxo context, which risked
an Exxo session following homelab credential guidance. Under the allow-list,
`run-with-secrets` is simply absent from `shared_skills()`, so exxo's
curated dir never contains the repo copy — leaving only
`exxo-ops:run-with-secrets` there, while personal keeps the homelab one.
Since 2026-11-03 personal and reserve also load `exxo-ops:run-with-secrets`
beside the homelab copy; the descriptions are disjoint and the agents'
Environment block names the right one per context.
When promoting a skill to cross-account, check the plugin side for a name
collision first.

Moved-out skills: the four `squad-*` skills are the `gaia` plugin's
(`/gaia:member`, `/gaia:planner`, `/gaia:leader`, `/gaia:debug-review`) and the
Mantine skills are the `exxo-mantine` plugin's; the dotfiles copies, the six
moved agents and `scripts/vendor-mantine` were deleted (skills plan T9) and
`claude-sync` prunes the dangling links it made in each curated context. The
Mantine MCP server still reaches every context through `mcp.shared.json`.

Not a delivery path you manage: Claude Code itself caches the claude.ai
ACCOUNT skills (`anthropic-skills:*` — docx, pdf, skill-creator, …) under
`<context>/skills/synced/` (manifest.json + a bucket dir; first seen
2026-09-27). It is per-account and self-refreshing. In personal it appears as
`files/claude/skills/synced/` via the whole-dir symlink and is gitignored;
claude-sync's curated path skips it (`is_cc_managed()`) instead of adopting it
into the repo. Never vendor, commit or hand-edit it — account skills are
managed on claude.ai.

## Subagent definitions: same two shapes as skills

Dedicated subagents live in `files/claude/agents/<name>.md` (frontmatter
`name`, `description`, `model`; body = the procedure, which restates the
environment mechanics a subagent doesn't inherit). The personal-account contexts (personal, reserve) get
`agents` as a whole-directory symlink to that dir; exxo and
exxo-personal get a real `agents/` directory of per-file symlinks for the
names in `shared_agents()` in `scripts/claude-sync` (currently `git-pr-ops`,
`sanity-cms`, `ux-designer`). The moved agents are `exxo-common:implementer`, `exxo-common:reviewer`,
`exxo-common:investigator`, `exxo-common:design-architect`, `exxo-common:conformity-reviewer` and
`exxo-common:notion-ops`, invoked namespaced from the plugin, not linked. Same allow-list and adoption rules as skills: a new agent is
personal-only until named there, and a real file created in a curated
`agents/` dir is adopted into the repo on the next sync. Verified 2026-10-23
that Claude Code follows both a symlinked `agents/` dir and symlinked agent
files. `claude-sync --diff` reports each agent's link state. The experimental
`ux-designer` (promoted to exxo on 2026-11-05 at Tim's request, so it is in
`shared_agents()` and `shared_skills()`) agent is a thin
definition pinned to opus with no `tools:` allowlist (so the Figma tools,
`mcp__figma__*` from the managed server, are unrestricted) that loads the `ux-designer` skill; the skill itself runs in
whichever session invokes it and launches nothing (revised 2026-11-06).

The delegation policy in `CLAUDE.md.shared` routes to these first, with
`general-purpose` as the stated-reason fallback. Progress is measured with
`scripts/claude-usage-scan` against
`docs/superpowers/specs/2026-10-23-usage-baseline.json` (goal: general-purpose
under 25% of subagent tokens by 2026-11-22). The policy also requires an
explicit `model` on every `general-purpose` launch (an omitted one inherits the
orchestrator's own model, e.g. Fable); the shared `Agent` PreToolUse hook
`scripts/claude-agent-model-guard` denies one without it, except where
`CLAUDE_CODE_SUBAGENT_MODEL` is set (the exxo-openrouter context) — it fails
open on any error.

## Plugins kept off by default (lazy load)

`notion@claude-plugins-official` and `vercel@claude-plugins-official` are
`false` in `settings.shared.json`: their skills were unused, their listing cost
every turn. Enable one for a session with `/plugin` when a task needs it; the
next `claude-sync` turns it back off. Explicit `false`, not a deleted key — the
merged settings file replaces the live one, and an absent key leaves an
installed marketplace plugin on. Notion in exxo goes through the
`claude_ai_Notion` account connector via the `notion-ops` agent; the legacy
hand-added `notion` server is retired with `claude mcp remove -s user notion`
under each CLAUDE_CONFIG_DIR. `linear@claude-plugins-official` stays on because
theparentedit's `linear-tpe` skill names `mcp__plugin_linear_linear__*` tools.
Figma reaches every context as the repo-managed `figma` server in
`mcp.shared.json` (tools `mcp__figma__*`); the claude.ai Figma connector and the
account-synced `design` plugin (`<context>/plugins/synced/`, not managed by the
fragments, listed under differing marketplace ids per account) are not relied on.
The Figma skills and the design skills come from two fragment-declared plugins
with one id in every context: `figma@claude-plugins-official` and
`design@knowledge-work-plugins` (marketplace
`git@github.com:anthropics/knowledge-work-plugins.git`, SSH). A hash-checked
overlay in another project enables them by exactly these ids. After a
`claude-sync`, each context needs `claude plugin install` once for each.

## Managed preferences: top-level `.claude.json` keys

The fourth managed artefact, merged exactly like `.mcpServers` above (same
seed, checksum guard, no-op skip, atomic mode-preserving swap). Optional
`files/claude/prefs.shared.json` + `prefs.<account>.json`, account wins per
key; only `prefs.personal.json` exists today (personal and reserve). Managed
keys win, every other key in `.claude.json` is untouched, and `--diff` prints
key names with current/missing/differs, never values. The fragment is the
allow-list, so nothing is managed unless named.

- Qualifies: user preferences and one-time dialog dismissals.
- Never qualifies: account or login state, oauth data, caches, counters,
  migration markers, paths, `projects`.
- The `unpin*LaunchEffort` flags stop a model's launch default effort
  overriding the `effortLevel` pin.

Tests: `tests/claude-sync-prefs.sh`.

## What is deliberately NOT shared or synced

- **A context-level `settings.local.json`** — not allowed: claude-sync backs
  it up as `settings.local.json.bak-<ts>` and removes it (`--diff` reports it
  by rule counts only). Promote anything worth keeping into
  `settings.shared.json` / `settings.<account>.json`.
- **Permission approvals** — per repository, in `.claude/settings.local.json`
  at the repo root, untouched by claude-sync. (The audit's `--fix-local`
  prunes them on request; nothing does so automatically.)
- **Auto-memory** — per context, under `<context>/projects/<cwd-slug>/memory/`.
  Kept segregated on purpose (work/personal leakage); durable architecture
  facts belong here in this skill instead.
- **OpenRouter context state** — `~/.claude-exxo-openrouter` links only
  `plugins` to `~/.claude-exxo`. Its `projects/`, `history.jsonl`, `plans`,
  `tasks` and `todos` are its own, and there is no cross-provider resume:
  transcripts carry provider-specific thinking blocks, so a session started on
  Anthropic cannot be continued on OpenRouter or vice versa.
- **Reserve context state** — `~/.claude-reserve` shares NOTHING with
  `~/.claude-personal`: no overlay symlinks, so its `projects/`,
  `history.jsonl`, `plugins/`, `plans`, `tasks` and `todos` are its own and
  there is no cross-resume with personal. Deliberate: Tim wants no conflation
  of the two subscriptions on the Anthropic backend side (e.g. the desktop and
  mobile apps); any integration across them is our own tooling's job (the
  squad/kickoff `resume_group` keeps them apart for the same reason).
- **Login state** (`.claude.json`), sessions, history — per context. The
  exceptions are that file's `.mcpServers` key and the keys named in a
  `prefs.*.json` fragment, which claude-sync merges into (above); every other
  key in `.claude.json` is left exactly as Claude Code wrote it.

## Quick diagnosis

- Session sees Exxo skills in personal (or vice versa) → wrong
  CLAUDE_CONFIG_DIR. Concrete check: `echo $CLAUDE_CONFIG_DIR` —
  `/Users/tim/.claude-personal` for bare `claude`,
  `/Users/tim/.claude-reserve` for `claude-reserve`, `/Users/tim/.claude-exxo`
  for `claude-exxo`, `/Users/tim/.claude-exxo-personal` for
  `claude-exxo-personal`, `/Users/tim/.claude-exxo-openrouter` for the
  OpenRouter worker context; empty means the legacy default context (fine if
  launched deliberately via `claude-default` or an unpinned tool, wrong if
  an account wrapper was intended).
- `settings.local.json` vanished from a context → claude-sync retires it as
  drift (backup `settings.local.json.bak-<ts>` alongside); promote what you
  need into the fragments.
- A settings or CLAUDE.md change vanished → it was hand-written into a
  context file; promote it into the matching fragment (`settings.<account>.json`
  or `CLAUDE.md.shared`/`CLAUDE.md.<account>`) and re-run `claude-sync`.
- An MCP server is missing in one context but present in another → check
  whether it's managed. Credential-free servers belong in
  `files/claude/mcp.shared.json` (this now includes `Sanity`, OAuth-only
  since 2026-09-28 and no longer token-bearing; `datadog` and `boards`,
  OAuth-only and moved here on 2026-10-25 so exxo-personal gets them; and
  `playwright`, `workos` and `vercel`, moved here on 2026-10-30 after the
  reserve context was found without them) and reach every context on the next
  `claude-sync`. Notion is the claude.ai account connector, not a server
  here. Genuinely token-bearing ones are
  hand-added per context by design and simply haven't been added there yet —
  `claude mcp add -s user` under that CLAUDE_CONFIG_DIR. `claude-sync --diff`
  lists the managed names per context, and the unmanaged ones it is leaving
  alone, without printing any values.
- A managed server shows "Disabled for this project" in one context →
  `claude-sync --check` names it; a plain `claude-sync` resets it (see "MCP
  parity across the attended contexts").
- `sanity mcp configure` (Sanity CLI v8.x) hard-codes `~/.claude.json` and
  ignores `CLAUDE_CONFIG_DIR`, so it only ever reaches the legacy default
  context, never a real one — don't use it; add/change the server via the
  `mcp.shared.json` fragment instead.
- Targeting another context inline (`CLAUDE_CONFIG_DIR=~/.claude-exxo claude
  mcp ...`) has no effect for bare `claude` — the shell wrapper pins
  `CLAUDE_CONFIG_DIR` to personal and overrides the inline value. Use `env
  CLAUDE_CONFIG_DIR=<ctx> claude ...` or `command claude` instead.
- Two skills with one name → check both delivery paths; fix by editing
  `shared_skills()` in `claude-sync` (repo skills are personal-only unless
  named there), not by hand-deleting links.
- Moving an existing session to a new cwd takes three edits with the desktop
  app quit: move the transcript under the new cwd-slug in
  `<context>/projects/`, rewrite its embedded `"cwd":` fields, and update
  `cwd`/`originCwd` in the desktop session record
  (`~/Library/Application Support/<user-data-dir>/claude-code-sessions/**/
  local_*.json`) — the desktop record wins on resume.

History/references: dotfiles PR #17 (fragment split + exxo curation),
homelab #76, Linear ENG-20; CLAUDE.md shared+fragment sync added 2026-08-18
after two independently hand-duplicated copies were found with no sync
mechanism between them; repo-managed MCP servers and the vendored Mantine
materials added 2026-08-23. Deferred follow-ups tracked in
`files/claude/README.md`.
