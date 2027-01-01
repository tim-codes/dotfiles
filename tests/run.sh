#!/bin/bash
# Run the whole suite: every tests/*.sh (bash) and tests/test_*.py (python3 -I), discovered by
# pattern so a new test file is picked up with no edit here. --fast runs only the light tests
# in fast_tests below, which is what CI runs on pull requests. CI and humans run this same entry
# point. Exits non-zero if any test fails; a test whose prerequisite is missing is SKIPPED with
# a printed reason, never silently; under --fast it FAILS, so CI cannot lose coverage that way. Output of a passing test is hidden (-v shows it).
# Usage: bash tests/run.sh [-v] [--fast] [name-filter ...]     e.g. bash tests/run.sh claude-sync
# Env:   TESTS_KNOWN_FAILING  space-separated test names expected to fail (reported, not fatal)
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
verbose=0
fast=0
while :; do
    case "${1:-}" in
        -v)
            verbose=1; shift
            ;;
        --fast)
            fast=1; shift
            ;;
        -*)
            printf 'run.sh: unknown option: %s\n' "$1" >&2; exit 2
            ;;
        *) break ;;
    esac
done
filters=("$@")

# The pull request suite: lint, config validation, static rule checks and light unit tests. Opt-in,
# and kept to tests that take a few seconds and pass on Linux (CI runs them on ubuntu). Heavier
# suites (claude-machine-sync, claude-reauth, claude-kickoff*, claude-openrouter-guard, testlock,
# worktree-closedown) stay in the full run.
fast_tests=(
    # lint and static analysis
    static-checks.sh lint-staged.sh claude-agents-lint.sh claude-skills-lint.sh
    # config validation: what claude-sync builds, the live Gaia config, VS Code
    claude-sync-agents.sh claude-sync-args.sh claude-sync-local-settings.sh claude-sync-mcp.sh
    claude-sync-openrouter.sh claude-sync-permissions.sh claude-sync-prefs.sh claude-sync-todo-env.sh
    squad-agent-justfile-repos.sh squad-config-parity.sh squad-hooks-settings.sh vscode-config.sh
    # permission rules and the config audit
    test_attended_ask_rules.py test_claude_config_audit.py test_org_apply_deny.py
    # light unit tests
    build-lead-slice-plan.sh claude-bounded-watch-guard.sh claude-mcp-host.sh
    claude-openrouter-key.sh claude-openrouter-wrapper.sh claude-pr-create-guard.sh
    claude-session-env.sh git-config-local.sh npmrc-render.sh review-ci.sh testlock-status.sh
    ux-designer-peer.sh worktree-copy-local-env.sh test_claude_agent_model_guard.py
    test_claude_usage_scan.py
)
if [ $fast = 1 ]; then
    for t in "${fast_tests[@]}"; do
        # A renamed or deleted test must not drop out of CI unnoticed.
        [ -e "$here/$t" ] || {
            printf 'run.sh: fast_tests names a missing test: %s\n' "$t" >&2; exit 2
        }
    done
fi

# skip_reason <test-file-name>: print why the test cannot run here, or nothing if it can.
skip_reason() {
    local missing="" t
    for t in $(needs "$1"); do command -v "$t" >/dev/null 2>&1 || missing="$missing $t"; done
    [ -n "$missing" ] && printf 'missing tool(s):%s\n' "$missing"
}
# needs <test-file-name>: external tools the test cannot do without (declared here, not in the tests).
needs() {
    case "$1" in
        claude-kickoff*.sh | claude-sync-*.sh | squad-hooks-settings.sh | claude-config*) echo "jq" ;;
        claude-openrouter-wrapper.sh) echo "fish zsh" ;;
        vscode-config.sh) echo "zsh" ;;
        static-checks.sh) echo "actionlint fish jq ruff shellcheck shfmt yq zsh" ;;
        lint-staged.sh) echo "actionlint fish jq ruff shellcheck shfmt yq" ;;
        squad-config-parity.sh | squad-agent-justfile-repos.sh) echo "yq" ;;
    esac
}

pass=0
fail=0
skipped=0
known=0
failed=()
skips=()
for f in "$here"/*.sh "$here"/test_*.py; do
    [ -e "$f" ] || continue
    name=$(basename "$f")
    [ "$name" = run.sh ] && continue
    if [ $fast = 1 ]; then
        case " ${fast_tests[*]} " in *" $name "*) ;; *) continue ;; esac
    fi
    if [ ${#filters[@]} -gt 0 ]; then
        hit=0
        for p in "${filters[@]}"; do case "$name" in *"$p"*) hit=1 ;; esac; done
        [ $hit = 1 ] || continue
    fi
    reason=$(skip_reason "$name")
    if [ -n "$reason" ] && [ $fast = 1 ]; then
        printf 'FAIL  %s: %s\n' "$name" "$reason"
        fail=$((fail + 1))
        failed+=("$name"); continue
    fi
    if [ -n "$reason" ]; then
        printf 'SKIP  %s: %s\n' "$name" "$reason"
        skipped=$((skipped + 1))
        skips+=("$name"); continue
    fi
    case "$name" in
        *.py) cmd=(python3 -I "$f") ;;
        *) cmd=(bash "$f") ;;
    esac
    out=$(mktemp "${TMPDIR:-/tmp}/dotfiles-test.XXXXXX")
    start=$SECONDS
    "${cmd[@]}" >"$out" 2>&1 </dev/null
    rc=$?
    secs=$((SECONDS - start))
    # A test that skips parts of itself says so with a "skip:" line; surface those.
    grep -i '^skip' "$out" | sed "s/^/      ($name) /"
    if [ $rc -eq 0 ]; then
        printf 'PASS  %s (%ss)\n' "$name" "$secs"
        pass=$((pass + 1))
        [ $verbose = 1 ] && cat "$out"
    elif case " ${TESTS_KNOWN_FAILING:-} " in *" $name "*) true ;; *) false ;; esac; then
        printf 'KNOWN-FAIL  %s (%ss, exit %s): listed in TESTS_KNOWN_FAILING\n' "$name" "$secs" "$rc"
        known=$((known + 1))
    else
        printf 'FAIL  %s (%ss, exit %s)\n' "$name" "$secs" "$rc"
        fail=$((fail + 1))
        failed+=("$name")
        grep -v '^ok' "$out" | tail -40 | sed 's/^/    | /'
    fi
    rm -f "$out"
done

printf '\n%s passed, %s failed, %s skipped, %s known-failing\n' "$pass" "$fail" "$skipped" "$known"
[ ${#skips[@]} -gt 0 ] && printf 'skipped: %s\n' "${skips[*]}"
[ ${#failed[@]} -gt 0 ] && {
    printf 'FAILED: %s\n' "${failed[*]}"; exit 1
}
exit 0
