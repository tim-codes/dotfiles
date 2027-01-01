# List the recipes
default:
    @just --list

# Wire this clone up after checkout: the committed git hooks. Idempotent.
install: _hooks-install

# Fast checks: lint, config validation, light unit tests (what CI runs on pull requests)
check:
    @bash tests/run.sh --fast

# The full test suite, slow tests included; run before pushing. Takes name filters: just ci claude-sync
ci *filters:
    @bash tests/run.sh {{ filters }}

# Enable the committed native git hooks (.config/git/hooks.gitconfig). Needs git >= 2.54.
# Local config only, never the global hooks dir; covers every worktree of this clone.
[private]
_hooks-install:
    #!/usr/bin/env bash
    set -uo pipefail
    ver=$(git version | sed -E 's/^git version ([0-9]+)\.([0-9]+).*/\1 \2/')
    read -r major minor <<<"$ver"
    if [ "${major:-0}" -lt 2 ] || { [ "${major:-0}" -eq 2 ] && [ "${minor:-0}" -lt 54 ]; }; then
        echo "hooks: git >= 2.54 is required for config-based hooks (found: $(git version))." >&2
        echo "hooks: on macOS: brew install git, and make sure /opt/homebrew/bin precedes /usr/bin on PATH." >&2
        exit 1
    fi
    # Relative to the common .git/config, so it resolves to the primary checkout's copy and is
    # ignored while that file is absent.
    inc="../.config/git/hooks.gitconfig"
    if git config --local --get-all include.path 2>/dev/null | grep -Fxq "$inc"; then
        echo "hooks: include.path=$inc already present in .git/config"
    else
        git config --local --add include.path "$inc" || exit 1
        echo "hooks: added include.path=$inc to .git/config"
    fi

# Autofix lint on staged files, then block the commit on what is left (the pre-commit hook)
git-pre-commit:
    @scripts/lint-staged
