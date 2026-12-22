#!/bin/bash
# Tests for scripts/claude-machine-sync with a fake peer (CLAUDE_MACHINE_SYNC_FAKE_PEER_HOME:
# a second home directory on this machine, so no ssh). Cases: --peer is required; a dry run
# changes nothing; one-sided transcripts, memory files and scratch go both ways; a transcript
# that extends the other side's wins even when older; diverged transcripts are kept on both
# sides plus a .diverged-<host> copy of the other's; MEMORY.md and fs-breach-log.md are merged
# as a union of lines; a differing memory file keeps the newer and backs up the older; secrets,
# generated settings, history and build dirs are never copied; an overlay subdir that is a
# symlink and a context missing on one side are skipped; a second run changes nothing.
# Usage: bash tests/claude-machine-sync.sh
set -uo pipefail

SRC_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SYNC="$SRC_REPO/scripts/claude-machine-sync"
T="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$T"' EXIT
L="$T/local"; P="$T/peer"
fail=0
ok() { printf 'ok: %s\n' "$*"; }
bad() { printf 'FAIL: %s\n' "$*"; fail=1; }
check() { local d=$1; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }
run() { HOME="$L" CLAUDE_MACHINE_SYNC_FAKE_PEER_HOME="$P" "$SYNC" --peer fake "$@" > "$T/out" 2>&1; }
old() { touch -t 202501010000 "$@"; }

S=-Users-tim-proj
for h in "$L" "$P"; do
    mkdir -p "$h/.claude-reserve/projects/$S/memory" "$h/.claude-exxo/projects/$S" "$h/scratch/claude" "$h/claude"
    mkdir -p "$h/.claude-exxo-personal"
    ln -s "$h/.claude-exxo/projects" "$h/.claude-exxo-personal/projects"
    echo '{"generated":true}' > "$h/.claude-reserve/settings.json"
done
R="$L/.claude-reserve/projects/$S"; RP="$P/.claude-reserve/projects/$S"
# One-sided
echo '{"a":1}' > "$R/only-local.jsonl"
echo '{"p":1}' > "$RP/only-peer.jsonl"
mkdir -p "$RP/only-peer/subagents"; echo '{"s":1}' > "$RP/only-peer/subagents/agent-1.jsonl"
# Grown: peer extends local, but the peer copy is OLDER (mtime must not decide)
printf '{"l":1}\n' > "$R/grow.jsonl"; printf '{"l":1}\n{"l":2}\n' > "$RP/grow.jsonl"; old "$RP/grow.jsonl"
# Diverged
printf '{"x":"local"}\n' > "$R/div.jsonl"; printf '{"x":"peer-longer"}\n' > "$RP/div.jsonl"
# MEMORY.md union
printf '# Memory\n- [a](a.md) — local\n- [shared](s.md)\n' > "$R/memory/MEMORY.md"
printf '# Memory\n- [shared](s.md)\n- [b](b.md) — peer\n' > "$RP/memory/MEMORY.md"
# The same slug spelt differently on each side (APFS is case-insensitive)
mkdir -p "$L/.claude-reserve/projects/-Users-tim-Claude/memory" "$P/.claude-reserve/projects/-Users-tim-claude/memory"
printf -- '- [c1](c1.md) — local\n' > "$L/.claude-reserve/projects/-Users-tim-Claude/memory/MEMORY.md"
printf -- '- [c2](c2.md) — peer\n' > "$P/.claude-reserve/projects/-Users-tim-claude/memory/MEMORY.md"
old "$L/.claude-reserve/projects/-Users-tim-Claude/memory/MEMORY.md"
# Memory file differing: local newer
echo 'peer old' > "$RP/memory/note.md"; old "$RP/memory/note.md"
echo 'local new' > "$R/memory/note.md"
# Memory notes: a secret-sounding NAME syncs; a secret-looking VALUE is held back
echo 'The prod Mongo credential lives in 1Password item "h2gc mongo".' > "$R/memory/h2gc-prod-mongo-credential.md"
printf 'api key: %s\n' "sk-ant-FAKEfakeFAKEfake0123456789abcdef" > "$R/memory/leaky-note.md"
printf 'value = %s\n' "AbCdEfGh0123456789IjKlMnOp45678QrSt" > "$RP/memory/leaky-peer.md"
echo 'commit: 0123456789abcdef0123456789abcdef01234567' > "$R/memory/hex-is-fine.md"
# Never copied
echo t > "$R/my-token.txt"; echo h > "$L/.claude-reserve/history.jsonl"
echo '{"peer":true}' > "$P/.claude-reserve/settings.json"
mkdir -p "$L/scratch/claude/x/node_modules/m" "$L/scratch/claude/x/.git"
echo n > "$L/scratch/claude/x/node_modules/m/i.js"; echo g > "$L/scratch/claude/x/.git/HEAD"
echo keep > "$L/scratch/claude/x/notes.md"; echo e > "$L/scratch/claude/x/.env"
# Context on one side only
mkdir -p "$P/.claude-personal/projects/$S"; echo '{}' > "$P/.claude-personal/projects/$S/z.jsonl"
# Notes
echo 'handoff' > "$P/claude/handoff.md"; echo 'k' > "$P/claude/atlassian.key"
printf '| t | s |\n|---|---|\n| 1 | local |\n' > "$L/claude/fs-breach-log.md"
printf '| t | s |\n|---|---|\n| 2 | peer |\n' > "$P/claude/fs-breach-log.md"

check "--peer is required" bash -c "HOME='$L' '$SYNC' >/dev/null 2>&1; [ \$? = 2 ]"

# Dry run first
run --dry-run; rc=$?
check "dry run exits 0" test "$rc" = 0
check "dry run: nothing pulled" test ! -e "$R/only-peer.jsonl"
check "dry run: nothing pushed" test ! -e "$RP/only-local.jsonl"
check "dry run: diverged reported" grep -q 'diverged: .claude-reserve/projects/.*/div.jsonl' "$T/out"
check "dry run: grow reported" grep -q 'transcripts extended on the peer (pull the longer): 1' "$T/out"

run --apply; rc=$?
[ "$rc" = 0 ] || cat "$T/out"
check "apply exits 0" test "$rc" = 0
check "one-sided local transcript pushed" test -f "$RP/only-local.jsonl"
check "one-sided peer transcript pulled" test -f "$R/only-peer.jsonl"
check "subagent transcript pulled" test -f "$R/only-peer/subagents/agent-1.jsonl"
check "grown transcript: longer copy wins although older" test "$(wc -l < "$R/grow.jsonl" | tr -d ' ')" = 2
check "grown transcript: old local copy backed up" bash -c "find '$L/.local/state/claude-machine-sync/backup' -name grow.jsonl | grep -q ."
check "diverged: local original untouched" grep -q local "$R/div.jsonl"
check "diverged: peer original untouched" grep -q peer-longer "$RP/div.jsonl"
H="$(hostname -s)"
check "diverged: local has the peer's copy" grep -q peer-longer "$R/div.diverged-$H.jsonl"
check "diverged: peer has the local copy" grep -q local "$RP/div.diverged-$H.jsonl"
for f in "$R/memory/MEMORY.md" "$RP/memory/MEMORY.md"; do
    check "MEMORY.md union in ${f#"$T"/}" bash -c "grep -q 'local' '$f' && grep -q 'peer' '$f' && [ \$(grep -c 'shared' '$f') = 1 ] && [ \$(grep -c '^# Memory' '$f') = 1 ]"
done
for f in "$L/.claude-reserve/projects/-Users-tim-Claude/memory/MEMORY.md" "$P/.claude-reserve/projects/-Users-tim-claude/memory/MEMORY.md"; do
    check "MEMORY.md union across slug case in ${f#"$T"/}" bash -c "grep -q c1 '$f' && grep -q c2 '$f'"
done
check "memory file: newer (local) wins on peer" grep -q 'local new' "$RP/memory/note.md"
check "memory file: older peer copy backed up" bash -c "grep -rq 'peer old' '$P/.local/state/claude-machine-sync/backup'"
check "memory note with a secret-sounding name syncs" test -f "$RP/memory/h2gc-prod-mongo-credential.md"
check "memory note holding a token-like value is held back" test ! -e "$RP/memory/leaky-note.md"
check "peer memory note with a high-entropy value is held back" test ! -e "$R/memory/leaky-peer.md"
check "hex digest is not mistaken for a secret" test -f "$RP/memory/hex-is-fine.md"
check "held-back notes are reported" bash -c "grep -q 'held back: .*leaky-note.md' '$T/out' && grep -q 'held back: .*leaky-peer.md' '$T/out'"
check "secret-named file not pushed" test ! -e "$RP/my-token.txt"
check "history.jsonl not pushed" test ! -e "$P/.claude-reserve/history.jsonl"
check "settings.json untouched" grep -q '"peer"' "$P/.claude-reserve/settings.json"
check "scratch note pushed" test -f "$P/scratch/claude/x/notes.md"
check "scratch node_modules not pushed" test ! -e "$P/scratch/claude/x/node_modules"
check "scratch .git not pushed" test ! -e "$P/scratch/claude/x/.git"
check "scratch .env not pushed" test ! -e "$P/scratch/claude/x/.env"
check "overlay symlink left alone" test -L "$L/.claude-exxo-personal/projects"
check "context missing locally not created" test ! -e "$L/.claude-personal"
check "note pulled" test -f "$L/claude/handoff.md"
check "key file in notes not pulled" test ! -e "$L/claude/atlassian.key"
check "fs-breach-log merged here" bash -c "grep -q '| 1 |' '$L/claude/fs-breach-log.md' && grep -q '| 2 |' '$L/claude/fs-breach-log.md'"
check "fs-breach-log merged on peer" bash -c "grep -q '| 1 |' '$P/claude/fs-breach-log.md' && [ \$(grep -c '^|---' '$P/claude/fs-breach-log.md') = 1 ]"
check "summary table printed" grep -q 'Transcripts / memory files per context' "$T/out"

# Second run: nothing further to move
sleep 1
run --apply; rc=$?
check "second apply exits 0" test "$rc" = 0
check "second run: no new or updated files" bash -c "! grep -E '(pull|push): [1-9]|[1-9][0-9]* updated' '$T/out'"
check "second run: no MEMORY.md merge needed" grep -q 'MEMORY.md to merge (union of lines):                0' "$T/out"

# --check: drift (the diverged transcript stays two files by design) -> exit 1, copies nothing
echo new > "$L/scratch/claude/x/later.md"
run --check; rc=$?
check "--check reports drift with exit 1" test "$rc" = 1
check "--check copies nothing" test ! -e "$P/scratch/claude/x/later.md"
check "--check and --apply are exclusive" bash -c "HOME='$L' CLAUDE_MACHINE_SYNC_FAKE_PEER_HOME='$P' '$SYNC' --peer fake --check --apply >/dev/null 2>&1; [ \$? = 2 ]"
# In step once the diverged pair and the leaky notes are gone
rm -f "$R"/div* "$RP"/div* "$R/memory/leaky-note.md" "$RP/memory/leaky-peer.md"
for n in a s b; do echo "$n" > "$R/memory/$n.md"; done   # the index entries' targets
for n in c1 c2; do echo "$n" > "$L/.claude-reserve/projects/-Users-tim-Claude/memory/$n.md"; done
run --apply
run --check; rc=$?
[ "$rc" = 0 ] || cat "$T/out"
check "--check exits 0 when in step" test "$rc" = 0
# A dangling MEMORY.md link counts as drift
echo '- [gone](gone.md)' >> "$R/memory/MEMORY.md"; cp "$R/memory/MEMORY.md" "$RP/memory/MEMORY.md"
run --check; rc=$?
check "dangling index link reported" bash -c "grep -q 'MEMORY.md -> gone.md' '$T/out'"
check "dangling index link is drift" test "$rc" = 1

# Layout drift: the same repo (by origin) at a different path under ~/dev on each side
for d in "$L/dev/exxo/platform/infra" "$P/dev/exxo/infra"; do
    mkdir -p "$d"; git -C "$d" init -q; git -C "$d" remote add origin git@example.com:org/infra.git
done
run --check
check "layout drift reported" grep -q 'differs: git@example.com:org/infra.git (here: exxo/platform/infra; peer: exxo/infra)' "$T/out"
check "layout drift counted" grep -q '1 repo(s) at different paths' "$T/out"

exit "$fail"
