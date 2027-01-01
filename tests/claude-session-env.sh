#!/bin/bash
# Tests for the per-session Claude Code environment scrub (6 Dec 2026): the
# canonical list (src/.config/claude-kickoff/session-env.list), the zsh and fish
# claude* wrappers that unset it for the launched process, and the tmux config that
# removes it from the tmux global environment. claude-kickoff's own cases live in
# tests/claude-kickoff.sh. Stubs `claude` on PATH and uses a fake $HOME; never
# touches a real tmux server or the real contexts.
# Usage: bash tests/claude-session-env.sh
set -uo pipefail

SRC_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIST="$SRC_REPO/src/.config/claude-kickoff/session-env.list"
TMUXCONF="$SRC_REPO/src/.tmux.conf"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
FH="$T/home"
mkdir -p "$FH/.claude-personal" "$FH/.config/claude-kickoff" "$T/bin" "$FH/proj"

fail=0
ok() { printf 'ok:   %s\n' "$*"; }
bad() {
    printf 'FAIL: %s\n' "$*"
    fail=1
}
has() { case "$1" in *"$2"*) ok "$3" ;; *) bad "$3 (wanted '$2' in: $1)" ;; esac; }

WANT="CLAUDECODE CLAUDE_CODE_ENTRYPOINT CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_CHILD_NOTES_DIR CLAUDE_CODE_SESSION_ATTENDED CLAUDE_CODE_SESSION_ID CLAUDE_CODE_BRIDGE_SESSION_ID CLAUDE_CODE_MESSAGING_SOCKET CLAUDE_CODE_MESSAGING_TOKEN CLAUDE_CODE_EXECPATH CLAUDE_CODE_STARTER_READS_FOLDER_SETTINGS CLAUDE_PID CLAUDE_EFFORT"
KEEP="CLAUDE_CONFIG_DIR CLAUDE_CODE_ENABLE_TODO_TOOLS CLAUDE_REAUTH_TTL_HOURS ENABLE_LSP_TOOL"

# --- the canonical list ---
names() { grep -v '^[[:space:]]*\(#\|$\)' "$1" | sort; }
[ -f "$LIST" ] && ok "list exists" || {
    bad "list missing: $LIST"; exit 1
}
for n in $WANT; do
    names "$LIST" | grep -qx "$n" && ok "list has $n" || bad "list lacks $n"
done
for n in $KEEP; do
    names "$LIST" | grep -qx "$n" && bad "list wrongly has setting-like $n" || ok "list leaves out $n"
done
[ "$(names "$LIST" | wc -l | tr -d ' ')" -eq "$(printf '%s\n' $WANT | wc -l | tr -d ' ')" ] \
    && ok "list has exactly the expected names" || bad "list has unexpected extra names"

# --- tmux: each name is removed from the global environment at server start ---
for n in $WANT; do
    grep -qE "^set-environment -gu $n\$" "$TMUXCONF" && ok "tmux.conf unsets $n globally" || bad "tmux.conf does not 'set-environment -gu $n'"
done
for n in $KEEP; do
    grep -qE "^[[:space:]]*set(-environment|env) .*\b$n\b" "$TMUXCONF" && bad "tmux.conf touches setting-like $n" || ok "tmux.conf leaves $n alone"
done
drift="$(grep -E '^set-environment -gu ' "$TMUXCONF" | awk '{print $3}' | grep -E '^(CLAUDE|CLAUDECODE)' | sort)"
[ "$drift" = "$(names "$LIST")" ] && ok "tmux.conf unset names equal the list" || bad "tmux.conf unset names differ from the list"

# --- wrappers: stub claude records what it can see ---
cat >"$T/bin/claude" <<'STUB'
#!/bin/sh
echo "cfg=${CLAUDE_CONFIG_DIR-UNSET}"
echo "todo=${CLAUDE_CODE_ENABLE_TODO_TOOLS-UNSET}"
echo "ttl=${CLAUDE_REAUTH_TTL_HOURS-UNSET}"
echo "leak=$(env | grep -E '^(CLAUDECODE|CLAUDE_CODE_(ENTRYPOINT|CHILD_SESSION|CHILD_NOTES_DIR|SESSION_ATTENDED|SESSION_ID|BRIDGE_SESSION_ID|MESSAGING_SOCKET|MESSAGING_TOKEN|EXECPATH|STARTER_READS_FOLDER_SETTINGS)|CLAUDE_PID|CLAUDE_EFFORT)=' | sed 's/=.*//' | tr '\n' ' ')"
echo "end"
STUB
chmod +x "$T/bin/claude"
cp "$LIST" "$FH/.config/claude-kickoff/session-env.list"

# Every name set, plus the setting-like ones that must survive.
POLLUTED=""
for n in $WANT; do POLLUTED="$POLLUTED $n=x"; done
POLLUTED="$POLLUTED CLAUDE_REAUTH_TTL_HOURS=7"
FNS="claude claude-personal claude-reserve claude-exxo claude-exxo-personal claude-exxo-openrouter claude-default"

if command -v zsh >/dev/null; then
    for fn in $FNS; do
        # shellcheck disable=SC2086
        out="$(env -i HOME="$FH" PATH="$T/bin:/usr/bin:/bin:/opt/homebrew/bin" $POLLUTED \
            zsh -f -c "source '$SRC_REPO/src/.zshrc' >/dev/null 2>&1; cd '$FH/proj' && $fn -p y" 2>&1)"
        has "$out" "leak=
" "zsh: $fn sees none of the session env"
        has "$out" "ttl=7" "zsh: $fn keeps CLAUDE_REAUTH_TTL_HOURS"
        case "$fn" in claude-default)
            has "$out" "cfg=UNSET" "zsh: $fn leaves CLAUDE_CONFIG_DIR unset"
            has "$out" "todo=1" "zsh: $fn sets the task-tool flag"
            ;;
        *) has "$out" "cfg=$FH/.claude" "zsh: $fn pins its context dir" ;; esac
    done
    # a polluted CLAUDE_CONFIG_DIR is replaced, not scrubbed away
    # missing list: loud failure naming the file, claude never runs
    mv "$FH/.config/claude-kickoff/session-env.list" "$T/list.bak"
    out="$(env -i HOME="$FH" PATH="$T/bin:/usr/bin:/bin:/opt/homebrew/bin" \
        zsh -f -c "source '$SRC_REPO/src/.zshrc' >/dev/null 2>&1; cd '$FH/proj' && claude -p y" 2>&1)"
    rc=$?
    { [ $rc -ne 0 ] && case "$out" in *session-env.list*) true ;; *) false ;; esac && case "$out" in *cfg=*) false ;; *) true ;; esac; } \
        && ok "zsh: missing list fails loudly and does not launch" || bad "zsh: missing list (rc=$rc): $out"
    mv "$T/list.bak" "$FH/.config/claude-kickoff/session-env.list"
else
    echo "note: zsh absent, skipping zsh checks"
fi

FISHF="$SRC_REPO/src/.config/fish/common.fish"
FISHFN="$SRC_REPO/src/.config/fish/functions"
if command -v fish >/dev/null; then
    for fn in $FNS; do
        # shellcheck disable=SC2086
        out="$(env HOME="$FH" PATH="$T/bin:$PATH" $POLLUTED \
            fish -c "set -p fish_function_path '$FISHFN'; source '$FISHF' 2>/dev/null; set -gx PATH '$T/bin' \$PATH; cd '$FH/proj'; $fn -p y" 2>&1)"
        has "$out" "leak=
" "fish: $fn sees none of the session env"
        has "$out" "ttl=7" "fish: $fn keeps CLAUDE_REAUTH_TTL_HOURS"
        case "$fn" in claude-default) has "$out" "cfg=UNSET" "fish: $fn leaves CLAUDE_CONFIG_DIR unset" ;;
            *) has "$out" "cfg=$FH/.claude" "fish: $fn pins its context dir" ;; esac
    done
    mv "$FH/.config/claude-kickoff/session-env.list" "$T/list.bak"
    out="$(env HOME="$FH" PATH="$T/bin:$PATH" \
        fish -c "set -p fish_function_path '$FISHFN'; source '$FISHF' 2>/dev/null; set -gx PATH '$T/bin' \$PATH; cd '$FH/proj'; claude -p y" 2>&1)"
    { case "$out" in *session-env.list*) true ;; *) false ;; esac && case "$out" in *cfg=*) false ;; *) true ;; esac; } \
        && ok "fish: missing list fails loudly and does not launch" || bad "fish: missing list: $out"
    mv "$T/list.bak" "$FH/.config/claude-kickoff/session-env.list"
else
    echo "note: fish absent, skipping fish checks"
fi

# structural: both wrappers read the canonical list rather than carrying a copy
grep -q 'session-env.list' "$SRC_REPO/src/.zshrc" && ok "zshrc references the canonical list" || bad "zshrc does not reference session-env.list"
grep -q 'session-env.list' "$SRC_REPO/src/.config/fish/functions/__claude_ctx.fish" && ok "__claude_ctx references the canonical list" || bad "__claude_ctx does not reference session-env.list"
grep -q 'session-env.list\|CLAUDE_SESSION_ENV_LIST' "$SRC_REPO/scripts/claude-kickoff" && ok "claude-kickoff references the canonical list" || bad "claude-kickoff does not reference session-env.list"
exit $fail
