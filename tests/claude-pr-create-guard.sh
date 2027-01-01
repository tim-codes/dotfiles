#!/bin/bash
# Table-driven tests for scripts/claude-pr-create-guard, the PreToolUse hook
# (Bash) that denies standalone work on gaia/* refs and makes a second claude/*
# PR to the same base the agent's own decision: deny on a file or CHANGELOG.md
# overlap until the body carries a `Separate-PR:` line, allow otherwise, and
# never ask. A fake `gh` on PATH answers from fixture files
# and logs every call; temp git repos give the cwd's remote, origin/HEAD and
# current branch. Nothing is pushed and no PR is created: the guard only parses.
# Also checks the wiring: the hook sits in settings.shared.json only (the user
# settings standalone sessions load), never in another fragment.
# Usage: bash tests/claude-pr-create-guard.sh
set -uo pipefail

SRC_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$SRC_REPO/scripts/claude-pr-create-guard"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$T/bin"

fail=0
ok() { printf 'ok:   %s\n' "$*"; }
bad() {
    printf 'FAIL: %s\n' "$*"
    fail=1
}

g() { git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@" >/dev/null 2>&1; }

# repo: on claude/topic, origin is a GitHub URL, origin/HEAD -> main.
# gaia-repo: same remote, checked out on gaia/task-7.
g init -q -b main "$T/repo"
g -C "$T/repo" commit -q --allow-empty -m init
g -C "$T/repo" remote add origin git@github.com:acme/widgets.git
g -C "$T/repo" update-ref refs/remotes/origin/main HEAD
g -C "$T/repo" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
g -C "$T/repo" checkout -q -b claude/topic
mkdir -p "$T/repo/src"
echo x >"$T/repo/src/app.py"
g -C "$T/repo" add src/app.py
g -C "$T/repo" commit -q -m "topic change"
# claude/notes (its own worktree): changes CHANGELOG.md only.
g -C "$T/repo" branch claude/notes main
g -C "$T/repo" worktree add -q "$T/notes" claude/notes
echo entry >"$T/notes/CHANGELOG.md"
g -C "$T/notes" add CHANGELOG.md
g -C "$T/notes" commit -q -m "changelog"
g clone -q "$T/repo" "$T/gaia-repo"
g -C "$T/gaia-repo" remote set-url origin git@github.com:acme/widgets.git
g -C "$T/gaia-repo" checkout -q -b gaia/task-7
mkdir -p "$T/repo/sub"

# Fake gh: logs argv; `pr list` prints $FAKE_GH_PRS (a file) filtered by
# --base against each entry's baseRefName; `repo view` prints $FAKE_GH_DEFAULT;
# `api repos/.../compare/...` prints the paths in $FAKE_GH_COMPARE (a file, one
# per line; exit 1 when unset). FAKE_GH_MODE=fail exits 1, =slow sleeps past the
# guard's timeout.
cat >"$T/bin/gh" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_GH_LOG"
case "${FAKE_GH_MODE:-}" in fail) exit 1 ;; slow) sleep 5; exit 0 ;; esac
if [ "$1 $2" = "pr list" ]; then
    base=""; prev=""
    for a in "$@"; do [ "$prev" = --base ] && base="$a"; prev="$a"; done
    jq -c --arg b "$base" '[.[] | select(.baseRefName == $b) | {number, title, headRefName, files}]' "$FAKE_GH_PRS"
elif [ "$1 $2" = "repo view" ]; then
    echo "${FAKE_GH_DEFAULT:-main}"
elif [ "$1" = api ] && [[ "$2" == repos/*/compare/* ]]; then
    [ -n "${FAKE_GH_COMPARE:-}" ] || exit 1
    cat "$FAKE_GH_COMPARE"
fi
EOF
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH" FAKE_GH_LOG="$T/gh.log" FAKE_GH_PRS="$T/prs.json"
export CLAUDE_PR_GUARD_LOG="$T/guard.jsonl"

# #11 overlaps claude/topic (src/app.py); #12 is disjoint; #13-#15 never count.
cat >"$T/prs.json" <<'EOF'
[
  {"number": 11, "title": "Fix the widget", "headRefName": "claude/widget-fix", "baseRefName": "main", "files": [{"path": "src/app.py"}]},
  {"number": 12, "title": "Docs pass", "headRefName": "claude/docs", "baseRefName": "main", "files": [{"path": "docs/guide.md"}]},
  {"number": 13, "title": "Tim's own", "headRefName": "tim/manual", "baseRefName": "main", "files": [{"path": "src/app.py"}]},
  {"number": 14, "title": "Same head", "headRefName": "claude/topic", "baseRefName": "main", "files": [{"path": "src/app.py"}]},
  {"number": 15, "title": "Other base", "headRefName": "tim/release-prep", "baseRefName": "release", "files": [{"path": "src/app.py"}]}
]
EOF
cat >"$T/disjoint.json" <<'EOF'
[
  {"number": 12, "title": "Docs pass", "headRefName": "claude/docs", "baseRefName": "main", "files": [{"path": "docs/guide.md"}]}
]
EOF
cat >"$T/changelog.json" <<'EOF'
[
  {"number": 16, "title": "Release notes", "headRefName": "claude/notes-2", "baseRefName": "main", "files": [{"path": "docs/CHANGELOG.md"}]}
]
EOF
echo '[]' >"$T/none.json"
printf 'Fix things.\n\nSeparate-PR: independent revert path for the permission change.\n' >"$T/body-separate.md"
printf 'Fix things.\n' >"$T/body-plain.md"
printf 'src/app.py\n' >"$T/compare-overlap.txt"
printf 'lib/other.py\n' >"$T/compare-disjoint.txt"

# run_guard <cwd> <command> [tool] -> prints deny | ask | allow | note | silent | invalid
# (note: no decision, only additionalContext for the agent)
run_guard() {
    local out
    out="$(jq -n --arg c "$2" --arg d "$1" --arg t "${3:-Bash}" \
        '{session_id:"s", cwd:$d, hook_event_name:"PreToolUse", tool_name:$t, tool_input:{command:$c}}' \
        | "$GUARD" 2>"$T/stderr")"
    printf '%s' "$out" >"$T/last"
    if [ -z "$out" ]; then
        echo silent
    else
        jq -r '.hookSpecificOutput | .permissionDecision // (if .additionalContext then "note" else "invalid" end)' <<<"$out" 2>/dev/null || echo invalid
    fi
    [ "$(jq -r '.hookSpecificOutput.permissionDecision // ""' <<<"$out" 2>/dev/null)" = ask ] && echo ask >>"$T/asks"
}
expect() { # <want> <cwd> <command> [description]
    : >"$FAKE_GH_LOG"
    local got
    got="$(run_guard "$2" "$3")"
    if [ "$got" = "$1" ]; then ok "${4:-$3} -> $1"; else bad "${4:-$3}: want $1, got $got ($(cat "$T/last"))"; fi
}
gh_calls() { [ -s "$FAKE_GH_LOG" ] && wc -l <"$FAKE_GH_LOG" | tr -d ' ' || echo 0; }

R="$T/repo"
G="$T/gaia-repo"

echo "# deny: gaia/* refs"
expect deny "$R" 'gh pr create --base gaia/trunk-x --title t --body b'
expect deny "$R" 'gh pr create -B gaia/trunk-x -t t'
expect deny "$R" 'gh pr create --base=gaia/trunk-x'
expect deny "$R" 'gh pr create -Bgaia/trunk-x'
expect deny "$R" 'gh pr create --head gaia/leader-fix --base main'
expect deny "$R" 'gh pr create -H acme:gaia/leader-fix'
expect deny "$G" 'gh pr create --base main --fill' 'pr create from a gaia/* current branch'
expect deny "$R" 'git push origin HEAD:gaia/leader-x'
expect deny "$R" 'git push origin claude/topic:refs/heads/gaia/trunk-1'
expect deny "$R" 'git push -u origin gaia/task-9'
expect deny "$R" 'git push origin +HEAD:gaia/x'
expect deny "$R" "git -C $G push" 'bare push on a gaia/* branch (git -C)'
expect deny "$R" "cd $G && git push origin HEAD" 'push HEAD after cd onto a gaia/* branch'
expect deny "$R" 'git status && gh pr create --base gaia/t' 'second command of a list'
expect deny "$R" 'FOO=1 agent/run -- gh pr create --base gaia/t' 'behind env and agent/run'
expect deny "$R" 'gh pr create --title "x" --base gaia/t | cat'
: >"$FAKE_GH_LOG"
run_guard "$R" 'gh pr create --base gaia/t' >/dev/null
reason="$(jq -r '.hookSpecificOutput.permissionDecisionReason' "$T/last")"
case "$reason" in *"gaia/* belongs to Gaia"*"role: orchestrator"*branches-and-prs.md*) ok "deny reason names the convention" ;; *) bad "deny reason: $reason" ;; esac
[ "$(gh_calls)" = 0 ] && ok "deny makes no gh call" || bad "deny made gh calls: $(cat "$FAKE_GH_LOG")"

echo "# deny: overlap with open claude/* PRs to the same base, until Separate-PR"
expect deny "$R" 'gh pr create --base main --title t --body b'
reason="$(jq -r '.hookSpecificOutput.permissionDecisionReason' "$T/last")"
case "$reason" in
    *"2 open PRs against \`main\` in acme/widgets"*'#11 "Fix the widget" (claude/widget-fix)'*'#12 "Docs pass" (claude/docs)'*"src/app.py (#11)"*"do not ask the operator"*"Separate-PR: <one-sentence reason>"*)
        ok "deny lists the PRs, the overlap and the agent's two options"
        ;;
    *) bad "deny reason: $reason" ;;
esac
case "$reason" in *'#13'* | *'#14'* | *'#15'*) bad "deny lists a non-claude, same-head or other-base PR: $reason" ;; *) ok "deny leaves out non-claude/*, same-head and other-base PRs" ;; esac
[ "$(gh_calls)" = 1 ] && ok "local branch: exactly one gh call (files come with the list)" || bad "gh calls: $(cat "$FAKE_GH_LOG")"
grep -q -- 'pr list -R acme/widgets --author @me --state open --base main' "$FAKE_GH_LOG" \
    && ok "pr list targets the cwd's repo, base and @me" || bad "pr list args: $(cat "$FAKE_GH_LOG")"
grep -q -- '--json number,title,headRefName,files' "$FAKE_GH_LOG" && ok "pr list asks for files" || bad "pr list json: $(cat "$FAKE_GH_LOG")"
expect deny "$R" 'gh pr create --fill' 'base from origin/HEAD'
expect deny "$R/sub" 'gh pr create --fill' 'cwd in a subdirectory'
expect deny "$R" 'gh pr create -R acme/widgets --fill' '-R matching the cwd remote'
expect deny "$R" 'gh pr create -R https://github.com/acme/widgets --fill' '-R as a URL'
expect deny "$R" "gh pr create --base main --body-file $T/body-plain.md" 'body file without Separate-PR'
expect deny "$R" "gh pr create --base main --body 'Separate-PR:'" 'empty Separate-PR reason'
FAKE_GH_PRS="$T/changelog.json" expect deny "$T/notes" 'gh pr create --base main --fill' 'both sides touch a CHANGELOG.md (different paths)'
grep -q 'CHANGELOG.md' "$T/last" && ok "changelog deny names CHANGELOG.md" || bad "changelog reason: $(cat "$T/last")"
FAKE_GH_PRS="$T/changelog.json" expect allow "$R" 'gh pr create --base main --fill' 'only an open PR touches a CHANGELOG.md: no conflict'
FAKE_GH_PRS="$T/disjoint.json" expect allow "$T/notes" 'gh pr create --base main --fill' 'only this branch touches CHANGELOG.md: no conflict'
FAKE_GH_COMPARE="$T/compare-overlap.txt" expect deny "$T" 'gh pr create -R acme/gadgets --head claude/topic --fill' '-R elsewhere: overlap from the compare API'
grep -q 'repo view acme/gadgets' "$FAKE_GH_LOG" && ok "-R elsewhere looks up the default branch" || bad "no repo view: $(cat "$FAKE_GH_LOG")"
grep -q 'pr list -R acme/gadgets' "$FAKE_GH_LOG" && ok "-R elsewhere lists that repo's PRs" || bad "pr list repo: $(cat "$FAKE_GH_LOG")"
grep -q 'api repos/acme/gadgets/compare/main...claude/topic' "$FAKE_GH_LOG" && ok "-R elsewhere compares base...head" || bad "compare call: $(cat "$FAKE_GH_LOG")"

echo "# allow: Separate-PR line, or no overlap"
: >"$CLAUDE_PR_GUARD_LOG"
expect allow "$R" "gh pr create --base main --title t --body-file $T/body-separate.md" 'Separate-PR in --body-file'
grep -q '"separate_pr": "independent revert path for the permission change."' "$CLAUDE_PR_GUARD_LOG" \
    && ok "Separate-PR reason logged" || bad "log: $(cat "$CLAUDE_PR_GUARD_LOG")"
grep -q 'gh pr create' "$CLAUDE_PR_GUARD_LOG" && bad "log carries command text" || ok "log carries no command text"
expect allow "$R" "gh pr create --base main --body \"Fix.

Separate-PR: needs its own review by infra.\"" 'Separate-PR in --body'
expect allow "$R" "gh pr create --base main -F $T/body-separate.md" 'Separate-PR via -F'
expect allow "$R/sub" "gh pr create --base main -F ../../body-separate.md" 'relative --body-file from a subdirectory'
FAKE_GH_PRS="$T/disjoint.json" expect allow "$R" 'gh pr create --base main --fill' 'no file overlap and no CHANGELOG.md'
grep -q '"rule": "no-overlap"' "$CLAUDE_PR_GUARD_LOG" && ok "no-overlap allow logged" || bad "log: $(cat "$CLAUDE_PR_GUARD_LOG")"
FAKE_GH_COMPARE="$T/compare-disjoint.txt" expect allow "$T" 'gh pr create -R acme/gadgets --head claude/topic --fill' '-R elsewhere: disjoint per the compare API'

echo "# compound commands: never a blanket allow"
expect deny "$R" 'gh pr create --base main --fill && echo done' 'overlap in a compound command still denies'
expect silent "$R" "gh pr create --base main --body-file $T/body-separate.md && echo done" 'Separate-PR in a compound command: no allow, normal flow'
FAKE_GH_PRS="$T/disjoint.json" expect silent "$R" 'git status; gh pr create --base main --fill' 'no overlap in a compound command: normal flow'
expect silent "$R" "FOO=1 gh pr create --base main --body-file $T/body-separate.md" 'env prefix: normal flow'
expect silent "$R" "gh pr create --base main --body-file $T/body-separate.md >$T/out" 'redirection: normal flow'
expect silent "$R" "gh pr create --base main --title \"\$(id)\" --body-file $T/body-separate.md" 'command substitution: normal flow'
expect silent "$R" "gh pr create --base main --body-file $T/body-separate.md --title x#; rm -rf $T/nothing" 'mid-word # then ; (not a comment to bash): normal flow'
expect silent "$R" "gh pr create --base main --body-file $T/body-separate.md --title x#
rm -rf $T/nothing" 'mid-word # then a newline: normal flow'
expect silent "$R" "gh pr create --base main --body-file $T/body-separate.md # trailing comment" 'any # at all: normal flow'
expect silent "$R" "./gh pr create --base main --body-file $T/body-separate.md" './gh is not gh: normal flow'
expect silent "$R" "/tmp/x/gh pr create --base main --body-file $T/body-separate.md" 'a path to another gh: normal flow'
expect deny "$R" "gh pr create --base main --body-file $T/body-separate.md --title x#; git push origin HEAD:gaia/x" 'a gaia push after x#; is still seen'
expect deny "$R" './gh pr create --base gaia/t' 'the gaia deny still matches a path to gh'
expect allow "$R" "gh pr create --base main --body 'a -> b

Separate-PR: quoted arrows are not redirection.'" 'quoted > in the body is still a plain command'
expect silent "$R" "agent/run -- gh pr create --base main --body-file $T/body-separate.md" 'agent/run wrapper: normal flow, its ask rule stands'

echo "# fail open with a note when the overlap cannot be checked"
expect note "$T" 'gh pr create -R acme/gadgets --head claude/topic --fill' 'compare API fails'
jq -e '.hookSpecificOutput.additionalContext | test("could not check file overlap")' "$T/last" >/dev/null \
    && ok "note says the overlap check was skipped" || bad "note: $(cat "$T/last")"

echo "# silent"
expect silent "$R" 'gh pr create --base release --title t' 'different base: claude/* PRs on main do not count'
FAKE_GH_PRS="$T/none.json" expect silent "$R" 'gh pr create --base main --fill' 'no open PRs'
expect silent "$R" 'echo "gh pr create --base gaia/x"' 'quoted text in echo'
expect silent "$R" "printf '%s' 'git push origin HEAD:gaia/x'" 'quoted push in printf'
expect silent "$R" 'git commit -m "gh pr create --base gaia/x"' 'quoted text in a commit message'
expect silent "$R" 'gh pr list --base gaia/trunk-1' 'pr list is not pr create'
expect silent "$R" 'gh pr view 12' 'pr view'
[ "$(gh_calls)" = 0 ] && ok "non-create gh command makes no gh call" || bad "gh called: $(cat "$FAKE_GH_LOG")"
expect silent "$R" 'git push origin claude/topic' 'push to claude/*'
expect silent "$R" 'git push' 'bare push on claude/*'
expect silent "$R" 'git status' 'not a pr-create command'
[ "$(gh_calls)" = 0 ] && ok "git command makes no gh call" || bad "gh called: $(cat "$FAKE_GH_LOG")"
expect silent "$R" 'ls -la' 'unrelated command'
: >"$FAKE_GH_LOG"
[ "$(run_guard "$R" 'gh pr create --base gaia/x' Write)" = silent ] && ok "non-Bash tool -> silent" || bad "non-Bash tool not silent"

echo "# fail open"
FAKE_GH_MODE=fail expect silent "$R" 'gh pr create --base main --fill' 'gh exits non-zero'
FAKE_GH_MODE=slow CLAUDE_PR_GUARD_TIMEOUT_S=1 expect silent "$R" 'gh pr create --base main --fill' 'gh times out'
mkdir -p "$T/nogh"
for t in python3 git jq; do ln -sf "$(command -v "$t")" "$T/nogh/$t"; done
PATH="$T/nogh:/usr/bin:/bin" expect silent "$R" 'gh pr create --base main --fill' 'gh missing from PATH'
expect silent "$T" 'gh pr create --base main --fill' 'cwd with no repo and no -R'
expect silent "$R" 'gh pr create --title "unbalanced' 'unparseable command'
out="$(printf 'not json' | "$GUARD")"
rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && ok "invalid stdin -> exit 0, no output" || bad "invalid stdin: rc=$rc out=$out"
printf '[]\n' >"$T/bad.json"
FAKE_GH_PRS="$T/bad.json" expect silent "$R" 'gh pr create --base main --fill' 'empty listing'

[ -s "$T/asks" ] && bad "the guard returned ask $(wc -l <"$T/asks" | tr -d ' ') time(s)" || ok "the guard never returns ask"
grep -q '"ask"' "$GUARD" && bad "guard source still emits ask" || ok "guard source has no ask decision"

echo "# wiring: standalone settings fragment only"
C="$SRC_REPO/files/claude"
n="$(jq '[.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[] | select(.command | contains("scripts/claude-pr-create-guard"))] | length' "$C/settings.shared.json")"
[ "$n" = 1 ] && ok "settings.shared.json wires the guard once on Bash" || bad "settings.shared.json wiring count: $n"
jq -e '[.hooks.PreToolUse[] | .hooks[] | select(.command | contains("claude-pr-create-guard")) | .command | endswith("# claude-pr-create-guard")] | all' "$C/settings.shared.json" >/dev/null \
    && ok "guard command carries its # claude-pr-create-guard tag" || bad "guard tag missing"
for f in "$C"/settings.*.json; do
    [ "$(basename "$f")" = settings.shared.json ] && continue
    grep -q claude-pr-create-guard "$f" && bad "$(basename "$f") also wires the guard" || ok "$(basename "$f") does not wire the guard"
done
for f in $(git -C "$SRC_REPO" ls-files 'src/.config/squad' 'files/claude/plugins'); do
    grep -q claude-pr-create-guard "$SRC_REPO/$f" && bad "$f (Gaia-side or plugin config) wires the guard"
done
ok "no Gaia-side or plugin config in this repo wires the guard"

[ "$fail" = 0 ] && echo "all claude-pr-create-guard tests passed"
exit "$fail"
