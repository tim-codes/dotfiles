#!/bin/bash
# Table-driven tests for scripts/claude-bounded-watch-guard, the PreToolUse hook
# (Bash) that denies a background wait (watch, until/while loop, sleep, gh pr
# checks) unless it starts with `timeout <N>` and N is at most 60 minutes.
# Also checks the wiring: the hook sits in settings.shared.json.
# Usage: bash tests/claude-bounded-watch-guard.sh
set -uo pipefail

SRC_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$SRC_REPO/scripts/claude-bounded-watch-guard"
fail=0
ok()  { printf 'ok:   %s\n' "$*"; }
bad() { printf 'FAIL: %s\n' "$*"; fail=1; }

# expect <deny|allow> <run_in_background true|false> <command>
expect() {
    local want=$1 bg=$2 cmd=$3 out got
    out=$(jq -n --arg c "$cmd" --argjson b "$bg" \
        '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c,run_in_background:$b}}' | "$GUARD")
    if printf '%s' "$out" | jq -e '.hookSpecificOutput.permissionDecision == "deny"' >/dev/null 2>&1; then got=deny; else got=allow; fi
    if [ "$got" = "$want" ] && { [ "$want" = deny ] || [ -z "$out" ]; }; then ok "$want: $cmd"; else bad "wanted $want, got $got ($out): $cmd"; fi
}

# allowed: bounded
expect allow true  'timeout 30m gh pr checks 12 -R a/b --watch'
expect allow true  'gtimeout 1h gh run watch 99'
expect allow true  "timeout 45m bash -c 'until gh pr view 1 --json mergedAt; do sleep 30; done'"
expect allow true  'timeout 3600 gh pr checks 1 --watch'
expect allow true  'timeout -k 10s 20m gh pr checks 1 --watch'
expect allow true  'GH_PAGER= timeout 5m gh pr checks 1 --watch'
# denied: unbounded or too long
expect deny  true  'gh pr checks 12 -R a/b --watch'
expect deny  true  'gh run watch 99'
expect deny  true  "until gh pr view 1 --json mergedAt; do sleep 30; done"
expect deny  true  'while true; do gh pr checks 1; sleep 60; done'
expect deny  true  'sleep 600 && echo done'
expect deny  true  'timeout 2h gh pr checks 1 --watch'
expect deny  true  'timeout 61m gh pr checks 1 --watch'
expect deny  true  'timeout 1d gh run watch 1'
expect deny  true  'echo start; timeout 30m true; gh pr checks 1 --watch'
# not applicable: foreground, or a background non-wait
expect allow false 'gh pr checks 12 --watch'
expect allow false 'sleep 5'
expect allow true  'pnpm dev'
expect allow true  'npm run dev -- --port 3001'
expect allow true  'cargo build --release'
expect allow true  'cloudflared tunnel run foo'

# fails open on junk input
if [ -z "$(printf 'not json' | "$GUARD")" ]; then ok "fails open on bad JSON"; else bad "bad JSON produced output"; fi

# wiring
if jq -e '[.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[].command | select(contains("claude-bounded-watch-guard"))] | length > 0' \
    "$SRC_REPO/files/claude/settings.shared.json" >/dev/null; then ok "wired in settings.shared.json"; else bad "not wired in settings.shared.json"; fi

exit "$fail"
