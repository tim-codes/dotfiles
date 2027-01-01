#!/bin/bash
# Tests for scripts/vscode-config. Fake $HOME and a stub `code` on PATH only; the
# real VS Code, its config and its extensions are never touched.
# Usage: bash tests/vscode-config.sh
set -uo pipefail

SRC_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$SRC_REPO/scripts/vscode-config"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
export HOME="$T/home"
mkdir -p "$HOME" "$T/bin"
if [ "$(uname -s)" = Darwin ]; then USER_DIR="$HOME/Library/Application Support/Code/User"; else USER_DIR="$HOME/.config/Code/User"; fi

# Stub code: --list-extensions prints $FAKE_INSTALLED (one per line); --install-extension logs the id.
cat >"$T/bin/code" <<'STUB'
#!/bin/bash
case "$1" in
  --list-extensions) printf '%s' "${FAKE_INSTALLED:-}" ;;
  --install-extension) echo "$2" >>"$STUB_LOG"; [ "$2" = "${FAKE_FAIL:-}" ] && exit 1; exit 0 ;;
esac
STUB
chmod +x "$T/bin/code"
export STUB_LOG="$T/code.log"
: >"$STUB_LOG"
export PATH="$T/bin:/usr/bin:/bin:/opt/homebrew/bin"

fail=0
ok() { printf 'ok:   %s\n' "$*"; }
bad() {
    printf 'FAIL: %s\n' "$*"
    fail=1
}
# setup-macbook and deps-up call the script directly, so it must be executable
[ -x "$SCRIPT" ] && ok "script is executable" || bad "script is not executable"
want_count=$(grep -v -E '^[[:space:]]*(#|$)' "$SRC_REPO/files/vscode/extensions.txt" | wc -l | tr -d ' ')

# a: fresh machine, a pre-existing real settings.json is moved aside, everything linked, every extension installed
mkdir -p "$USER_DIR"
echo '{"mine":true}' >"$USER_DIR/settings.json"
bash -c "zsh '$SCRIPT'" >"$T/a.out" 2>&1
rc=$?
[ "$rc" -eq 0 ] && ok "a: exit 0" || {
    bad "a: rc=$rc"
    cat "$T/a.out"
}
for f in settings.json keybindings.json mcp.json; do
    [ "$(readlink "$USER_DIR/$f")" = "$SRC_REPO/files/vscode/$f" ] && ok "a: $f linked" || bad "a: $f not linked"
done
grep -q mine "$USER_DIR/settings.json.pre-dotfiles" && ok "a: existing settings moved aside" || bad "a: backup missing"
[ "$(wc -l <"$STUB_LOG" | tr -d ' ')" = "$want_count" ] && ok "a: installed all $want_count" || bad "a: installs $(wc -l <"$STUB_LOG")"

# b: re-run on a converged machine installs nothing and keeps the backup
: >"$STUB_LOG"
FAKE_INSTALLED="$(grep -v -E '^[[:space:]]*(#|$)' "$SRC_REPO/files/vscode/extensions.txt" | tr '[:upper:]' '[:lower:]')" \
    bash -c "zsh '$SCRIPT'" >"$T/b.out" 2>&1
rc=$?
[ "$rc" -eq 0 ] && ok "b: exit 0" || bad "b: rc=$rc"
[ ! -s "$STUB_LOG" ] && ok "b: nothing installed" || bad "b: reinstalled: $(cat "$STUB_LOG")"
grep -q mine "$USER_DIR/settings.json.pre-dotfiles" && ok "b: backup untouched" || bad "b: backup lost"

# c: a failing extension is reported and makes the run fail, the rest still install
first=$(grep -v -E '^[[:space:]]*(#|$)' "$SRC_REPO/files/vscode/extensions.txt" | head -1)
: >"$STUB_LOG"
FAKE_FAIL="$first" bash -c "zsh '$SCRIPT'" >"$T/c.out" 2>&1
rc=$?
[ "$rc" -ne 0 ] && ok "c: non-zero on failure" || bad "c: rc=0"
grep -q "failed to install $first" "$T/c.out" && ok "c: names the failure" || bad "c: failure not named"
[ "$(wc -l <"$STUB_LOG" | tr -d ' ')" = "$want_count" ] && ok "c: others still attempted" || bad "c: attempts $(wc -l <"$STUB_LOG")"

# d: no code on PATH is a skip, not an error
PATH="/usr/bin:/bin" bash -c "zsh '$SCRIPT'" >"$T/d.out" 2>&1
rc=$?
{ [ "$rc" -eq 0 ] && grep -q skipping "$T/d.out"; } && ok "d: skips without code" || bad "d: rc=$rc"

exit "$fail"
