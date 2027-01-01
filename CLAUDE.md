# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is a personal dotfiles repository for macOS and Linux development environment setup. It uses GNU Stow for symlink management and provides shell configurations for both Fish and Zsh.

## Key Commands

### Initial Setup
- `scripts/bootstrap` - Fresh-machine bootstrap (curl-able from main): Xcode CLT, 1Password SSH agent config, clone to ~/dev/dotfiles, then runs init
- `~/dev/dotfiles/scripts/ssh-prereq` - Prerequisite, run first by bootstrap and init: routes ssh through the 1Password agent and verifies GitHub SSH auth (all clones are SSH-only). Manual part: 1Password installed, signed in, SSH agent enabled
- `~/dev/dotfiles/scripts/init` - Complete setup, safe to re-run on an existing machine: generated machine-local files (alacritty `local.toml`, ghostty `local.conf`, theme indirection) are re-rendered and converge (hand-edited ones like `local.sh` are create-once); ends with `claude-contexts` + `claude-sync`
- `~/dev/dotfiles/scripts/setup-macbook` - macOS-specific setup
- `~/dev/dotfiles/scripts/setup-linux` - Linux-specific setup

### Maintenance
- `~/dev/dotfiles/src/bin/deps-up` - Update all dependencies (brew, cargo, npm, pnpm)
- `~/dev/dotfiles/scripts/brew-update` - Update Homebrew packages
- `~/dev/dotfiles/scripts/gcloud-setup` - Idempotent gcloud Python setup: python@3.12 virtualenv (`~/.config/gcloud/virtenv`) with numpy; called by setup-macbook and deps-up. Shell configs export `CLOUDSDK_PYTHON` at the virtualenv python (Homebrew default 3.14 breaks gcloud)
- `~/dev/dotfiles/scripts/pwsh-modules` - Idempotent PowerShell module install (ExchangeOnlineManagement, current user, from PSGallery); called by setup-macbook and deps-up
- `~/dev/dotfiles/scripts/git-config-local` - Idempotent render of `~/.gitconfig.local`: this platform's 1Password `op-ssh-sign` path (mac/wsl/linux/windows). On Windows (Git Bash) also writes a real `~/.gitconfig` including the repo baseline, because MSYS copies instead of symlinking so stow cannot own that file. Retires the superseded `~/.gpg.gitconfig`. On WSL it also pins `allowedSignersFile` to a **Windows** path (the Windows-side checkout): git verifies with `gpg.ssh.program` too, and there that is a Windows binary which cannot read `/home/...`, so a Linux path makes every signature verify as `U`. Called by `init`; test `bash tests/git-config-local.sh`
- `~/dev/dotfiles/scripts/claude-mcp-host [--diff]` - Apply host-only MCP servers from `files/claude/mcp.host.<hostname>.json` (e.g. `nvidia-app` on odin-win11) via `claude mcp add-json -s user`, skipping ones already current; silent no-op on a host with no fragment. Separate from claude-sync because the Windows host has no contexts and no jq. Called by `init`; test `bash tests/claude-mcp-host.sh`
- `~/dev/dotfiles/scripts/npmrc-render` - Idempotent render of `~/.npmrc` (mode 600: `@exxo-labs:registry` + `_authToken` for npm.pkg.github.com) from the 1Password item "[EXXO] github npm read PAT" (Exxo Engineering); rewrites only when content differs, never prints the token. Token via `agent-run` when `NPM_READ_PAT=1p:<item-uuid>` is in `~/.config/exxo/agent.env` (Exxo secret cache), else live `op read`. Called by deps-up before pnpm-globals; test `bash tests/npmrc-render.sh`
- `~/dev/dotfiles/scripts/pipx-packages` - Idempotent pipx installs (ansible), each pinned with `--python` to the python@3.12 keg; reinstalls a venv whose interpreter is missing or not 3.12; called by setup-macbook and deps-up
- `~/dev/dotfiles/scripts/cargo-update` - Update Rust packages
- `~/dev/dotfiles/scripts/firefox-prefs` - Link codified Firefox prefs into each installation's active profile (only needed for a new profile/machine; the link means repo edits apply on Firefox restart)
- `restow` - Update symlinks after adding new files to src/
- `claude-kickoff <prompt.md> [--account A] [--resume ID] [--dry-run]` - Launch a Claude session from a kickoff prompt file (frontmatter `cwd/context/model/effort`, optional `agent`/`name` → `--agent`/`--name`, body as the prompt); the attended launcher for squad lanes (the broker launches its own members). Source `scripts/claude-kickoff`, on PATH via the `src/bin` symlink; contexts come from `src/.config/claude-kickoff/contexts.toml` (stowed to `~/.config/claude-kickoff/`; needs `yq`); exit codes in `--help`; a builder lane (`role` set or a `/gaia:planner` body; `tier: attended` opts out) gets Gaia's role fragment via `squad roles render` (exit 6 if it fails); tests `bash tests/claude-kickoff.sh`, `tests/claude-kickoff-trust.sh`, `tests/claude-kickoff-role.sh`. `claude-config-audit --roles <dir>` checks role fragments' deny floor (`tests/squad-roles-floor.sh`). The prompt template stows to `~/claude/prompts/_template.md` (`src/claude/prompts/`)
- `testlock <command...>` - Run at most `TESTLOCK_SLOTS` heavy commands (test runs or builds, default 2) at a time across every session on the machine, and only while the 1-minute load average is under `TESTLOCK_MAX_LOAD` (default 20): a `mkdir` lock with stale-pid reclaim, `timeout` kill after `TESTLOCK_TIMEOUT_S` (default 2400), exit code passed through; lock dir `${XDG_RUNTIME_DIR:-/tmp}/testlock-$USER.d` (`TESTLOCK_DIR`; slot 2 adds `.2`). Source `src/bin/testlock`, on PATH via Stow; bash 3.2 safe; test `bash tests/testlock.sh`. `testlock --status` shows slots in use, holders, waiters and load: read it first when lanes look slow (what a lane runs at all: Exxo-Labs/skills `agent-conventions/lane-verification.md`)
- `review-ci <checkout> <sha>` - A reviewer's one CI run for a head with no CI to read: `just install && just ci` once in a detached scratch worktree of a full 40-hex sha under `$REVIEW_CI_SCRATCH_DIR` (falls back to `$GAIA_SCRATCH_DIR`; required), prints the log tail, always removes the worktree; no push, tag or `gh`. Source `src/bin/review-ci`; test `bash tests/review-ci.sh`
- `worktree-closedown [--dry-run] <repo-path> <branch|/abs/worktree>` - Close down a finished worktree safely by construction: refuses unless it is a linked worktree on a non-default branch, origin/HEAD is set, tree and submodules are clean, the branch is merged (ancestor of origin/<default>, or a merged PR whose head equals or contains the local tip) and no claude session runs there; then relocates transcripts, `wt remove -D`, deletes the local branch; never touches remotes. Pre-approved globally (`Bash(worktree-closedown:*)`). Source `scripts/worktree-closedown`, on PATH via `src/bin`; test `bash tests/worktree-closedown.sh`
- `claude-machine-sync --peer <host> [--check | --apply]` - Union-sync Claude working state with the other Mac over ssh, both ways: every context's `projects/` (transcripts, subagent transcripts, auto-memory), `plans/`, `todos/`, `tasks/`, `~/scratch/claude/` and the plain notes in `~/claude/`. Dry run by default; `--check` reports drift (incl. repos at different paths under `~/dev`) and exits 1; never deletes; newer wins with the replaced file kept under `~/.local/state/claude-machine-sync/backup/<run>/`; a transcript that extends the other side's wins, diverged ones are kept both ways as `.diverged-<host>.jsonl`; `MEMORY.md` and `fs-breach-log.md` merge as a union of lines; memory notes sync whatever their name, unless their content looks like a secret value. Never copies credentials, claude-sync output, runtime state or build dirs. See `docs/claude-machine-sync.md`. Source `scripts/claude-machine-sync`, on PATH via `src/bin`; test `bash tests/claude-machine-sync.sh`
- `ux-designer-peer start|stop` - EXPERIMENTAL: opens/closes a ux-designer peer session window. Not used by the `ux-designer` skill (which runs in-session); kept for a possible future provisioning skill; source `scripts/ux-designer-peer`, on PATH via `src/bin`; test `bash tests/ux-designer-peer.sh`
- `~/dev/dotfiles/scripts/tmux-plugins [--update]` - Converge tmux plugins on `.tmux.conf` (install missing, remove dropped, build tmux-home); called by setup-macbook and deps-up
- `doctor-merged-branches [--dry-run] [repo-dir ...]` - Delete branches of merged GitHub PRs (local + origin) whose tip is exactly the merged head, skipping open-PR names, worktree checkouts and main; lists and confirms per repo. Fish function (`src/.config/fish/functions/`), deliberately interactive-fish only (not on PATH for Claude sessions)
- `emu-sync [-n|--dry-run] [-y|--yes] [--push|--pull]` - Sync `~/rom/switch/astris` (Switch emulator data) between the two MacBooks by rsync over SSH, run from either: the side with the newest file wins, with a preview and a prompt; overwritten files are kept under `~/rom/switch/.emu-sync-backups/` on the receiving Mac. Also syncs `~/rom/.claude` (game skills) and `~/rom/switch/stardew-modding` both ways, newer file wins, nothing deleted. Fish function (`src/.config/fish/functions/`); needs SSH to the other Mac (its alias in `~/.ssh/config`, Remote Login on)

### Development
- No build/compile step required - this is a configuration repository
- Run `just install` once per clone: it enables the pre-commit hook (`.config/git/hooks.gitconfig` → `just git-pre-commit` → `scripts/lint-staged`), which autofixes lint on staged files only (trailing whitespace, `shfmt -i 4 -ci -bn`, `fish_indent`, ruff imports and unused code) and blocks what `tests/static-checks.sh` still rejects. `--no-verify` only with a stated reason; opt out with `git config --local hook.just-git-pre-commit.enabled false`
- Tests live in `tests/` (bash and python); run them all with `just ci` (`bash tests/run.sh`) on a macOS workstation before pushing. CI runs only the light ones (lint, config validation, static rule checks, quick unit tests) on pull requests (`just check`, i.e. `bash tests/run.sh --fast`: the `fast_tests` list in `tests/run.sh`, on ubuntu); the full suite in CI is manual dispatch only, and no check is required to merge, so the local full run is still the gate. Add a test to `fast_tests` only if it takes a few seconds and passes on Linux. Configuration files themselves are validated by their respective applications

## Architecture

### Directory Structure
- `scripts/` - Setup and maintenance scripts
- `src/` - Configuration files managed by Stow (symlinked to `~/.config/`)
- `src/bin/` - Custom utility scripts (gitignored by default — add a `!` negation in .gitignore per file)
- `src/Library/LaunchAgents/` - launchd user agents; stows into the existing real `~/Library/LaunchAgents/`
- `docs/adr/` - Architecture decision records
- `assets/` - Fonts and other static resources

### Configuration Loading Order

**Fish Shell:**
```
config.fish > local.sh, $platform.fish > common.fish, local.fish
```

**Zsh and bash** — both load one shared file, `~/.config/shell/common.sh`,
which sources `local.sh` and builds PATH:
```
zsh:   .zshenv > common.sh > local.sh          (EVERY zsh, incl. non-interactive)
       [login]       /etc/zprofile (path_helper) > .zprofile > common.sh again
       [interactive] .zshrc  (mise activate + extras)
bash:  .bashrc > common.sh > local.sh, then interactive-only aliases/prompt
```

- **zsh is the login shell** on these machines (`scripts/setup-linux` runs
  `chsh -s $(which zsh)`, macOS defaults to `/bin/zsh`) even though interactive
  use is fish. ssh one-liners, cron, scripts and Claude Code all land in zsh,
  and `.zshenv` is the only file they read — so nothing shared may live in
  `.zshrc`.
- zsh is the redundant fallback, brought **toward** fish parity for the cheap
  parts only. Variables and PATH (including the gcloud SDK bin and
  `LSCOLORS`) live in `common.sh`; `.zshrc` (interactive only) carries `mise activate` (non-interactive zsh gets the mise shims dir from `common.sh` instead),
  the Claude context wrappers (`claude`, `claude-personal`, `claude-reserve`, `claude-exxo`,
  `claude-exxo-personal`, `claude-exxo-openrouter`, `claude-default`, one
  `_claude_ctx` helper and one context-dir list, mirroring fish's
  `__claude_ctx`) and the plain one-line aliases shared with fish and
  `.bashrc`. Prompt, completions, functions with fish machinery (`md`, `tx`,
  `theme`, `restow` ...) and fish abbreviations stay fish-only.
- `.zprofile` re-sources `common.sh` because macOS's `/etc/zprofile` runs
  `path_helper`, which reorders PATH *and* adds the `/etc/paths.d` entries
  after `.zshenv` has already run.
- Earlier versions of this file described `zsh_$platform`/`zsh_common` files.
  They never existed, and `local.sh` sourcing was commented out in both
  `.zshenv` and `.zprofile` — zsh had no shared config at all.

### Key Configuration Files
- `~/.config/local.sh` - Environment variables (shared between all three shells)
- `~/.config/shell/common.sh` - Shared bash+zsh config: variables + PATH
- `~/.config/fish/local.fish` - Fish-specific overrides
- `src/.config/fish/functions/<name>.fish` - Fish functions of more than a few lines, one per file, autoloaded on first call (fish convention) rather than parsed at every shell start. Stow links them individually into the real `~/.config/fish/functions/`, next to fisher's plugin files, so run `stow --target ~ src` after adding one. Short functions and aliases stay in `common.fish`; the `help` picker reads both
- `~/.gpg.gitconfig` - GPG signing configuration

### Stow Integration
The repository uses GNU Stow to manage symlinks. All files in `src/` are symlinked to the home directory structure. After adding new files to `src/`, run `restow` to update symlinks.

### Platform Detection
The setup scripts automatically detect platform (`mac` or `linux`) and load appropriate configurations. Platform-specific files are named with suffixes like `mac.fish` or `zsh_mac`.

## Editing Workflow

**Always use a git worktree for branch work in this repo — never switch
branches in the primary `~/dev/dotfiles` checkout.** Stow symlinks the live
config on this machine (`~/.zshrc`, `~/.config/fish/*`, the per-account
`~/.claude-*/CLAUDE.md` and `settings.json` that `scripts/claude-sync`
reads from here, etc.) straight into this checkout's `src/` — the symlink
targets are files on disk at a fixed path, not a particular git ref. Check
out a different branch in the primary checkout and every one of those live
files changes content immediately, machine-wide, including mid-edit or
half-finished branch state — until you check back out to `main`.

To edit anything, `wt switch --create <branch>` (worktrunk, config in
`src/.config/worktrunk/config.toml`) or equivalently `git worktree add
../dotfiles-<branch> -b <branch>`, and do the work there instead. The primary
checkout stays parked on `main`, so the symlinks keep resolving to `main`'s
content for the whole time a branch is being worked on, and the worktree
branches, commits, pushes and gets removed independently of it. Remove it with `wt remove <branch>`: worktrunk's pre-remove
hook relocates the Claude transcripts of sessions that ran there first
(see the worktree-closedown skill) - never a bare `git worktree remove`.

New worktrees also get the primary checkout's gitignored local config (`.env`,
`.env.local`, `agent.env`, `.envrc`, `*.local.*`, at any depth, e.g.
`deploy/.env`; never anything under `.claude/`, nor backup variants such as
`*.local.json.bak`) copied in automatically: worktrunk's `pre-start` hook
runs `src/bin/worktree-copy-local-env` (no overwrite, names printed, never
contents, fail-open). For a worktree made without `wt`, run
`worktree-copy-local-env <worktree>` yourself - don't ask the operator to.

## Important Notes

- The init script should be run from native terminal (not alacritty) for best compatibility
- Fisher plugin installation can be flaky between different shells
- Git commit signing uses 1Password SSH agent (key labeled "Git" in 1Password, deployed to ~/.ssh/git-signing.pub)
- Git signing: `src/.gitconfig` (stowed) is the shared baseline and carries the macOS
  op-ssh-sign path; it includes `~/.gitconfig.local` (GENERATED by `scripts/git-config-local`,
  which detects mac/wsl/linux/windows and writes that platform's op-ssh-sign) and
  `~/.gitconfig.private` (hand-written machine-local, never generated). Windows (Git Bash)
  has no stow — MSYS copies instead of symlinking — so the script also writes a real
  `~/.gitconfig` that includes the repo baseline by path, and points `allowedSignersFile`
  and `hooksPath` into the repo. The old `~/.gpg.gitconfig` is superseded (renamed aside);
  `src/.gitconfig` never included it
- Homebrew updates are throttled to run at most once every 20 minutes via timestamp check
- Scroll direction: LinearMouse reverses mice (its "bypass other apps" toggle leaves Logi Options+-managed MX mice alone; macOS stays "natural" for the trackpad) — see docs/adr/2026-08-17-per-device-scroll-direction.md
- Markdown reading: the `md` function (fish `src/.config/fish/functions/md.fish`, bash `src/.bashrc`) renders a file or stdin — mdcat at full terminal width when the doc contains tables (glow pads every table column to the same width), glow at a 100-col prose measure otherwise. Deliberately not piped through bat: both renderers drop all colour as soon as stdout is a pipe, so mdcat is forced with `--ansi` before `less -R` and glow renders straight to the terminal, using its own `-p` pager only when the output overflows the screen. glow's config is stowed at `src/.config/glow/glow.yml`; on macOS `scripts/setup-macbook` symlinks `~/Library/Preferences/glow/glow.yml` to it because glow reads only that path and ignores `--config`/`GLOW_CONFIG`.
- Firefox: prefs are codified in `src/.config/firefox/user.js` and symlinked into the profile — `about:config` edits reset on restart, change the repo file instead. A launchd watchdog (`src/bin/firefox-tab-watchdog`) flags runaway content processes; it ships in `warn` mode, flip `FF_WATCHDOG_MODE` to `enforce` in the plist to let it kill. See docs/adr/2026-08-22-firefox-resource-containment.md
- Squad GUI tunnel: `src/bin/squad-tunnel` and `src/Library/LaunchAgents/dev.tim.squad-tunnel.plist` host the squad GUI through the dev tunnel `exxo-tfo-squad`; the runbook (port, exit 78, re-login, activation) is `docs/runbooks/tunnel.md` in Exxo-Labs/gaia.
