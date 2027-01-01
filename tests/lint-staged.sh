#!/bin/bash
# Tests for scripts/lint-staged, the pre-commit autofix, in throwaway git repos. Cases: fixable
# lint is fixed in the commit and the working file; unstaged edits stay out of the commit and
# survive; an unfixable error blocks; modes, symlinks, deletions and odd names are kept; nothing
# is stashed. Where `just` is installed, the committed hook also runs it on a real `git commit`.
# Usage: bash tests/lint-staged.sh
set -uo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$T"' EXIT
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE
export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = t\n\temail = t@example.invalid\n[init]\n\tdefaultBranch = main\n' >"$GIT_CONFIG_GLOBAL"
fail=0
ok() { printf 'ok: %s\n' "$*"; }
bad() {
    printf 'FAIL: %s\n' "$*"
    fail=1
}
check() {
    local d="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi
}
not() { ! "$@"; }
eq() { [ "$1" = "$2" ]; }
fresh() {
    rm -rf "$T/r"
    mkdir -p "$T/r/scripts" "$T/r/tests" "$T/r/.config/git"
    cd "$T/r" || exit 1
    cp "$SRC/scripts/lint-staged" scripts/
    cp "$SRC/tests/static-checks.sh" tests/
    cp "$SRC/Justfile" .
    cp "$SRC/.config/git/hooks.gitconfig" .config/git/
    git init -q . && git add -A && git commit -qm base
}
lint() { scripts/lint-staged >"$T/out" 2>&1; }

fresh
printf 'if true\necho hi\nend\n' >a.fish
printf '#!/bin/bash\necho hi  \n\n\n' >'b c'
chmod +x 'b c'
printf 'import sys, os\nprint(os.sep)\n' >c.py
ln -s a.fish link
git add -A
check "fixable files pass" lint
check "fish is indented in the index" eq "$(git show :a.fish)" "$(printf 'if true\n    echo hi\nend')"
check "trailing space and blank lines go" eq "$(git show ':b c' | od -c)" "$(printf '#!/bin/bash\necho hi\n' | od -c)"
check "unused import goes" eq "$(git show :c.py | head -1)" "import os"
check "working files get the same fixes" git diff --quiet
check "mode is kept" eq "$(git ls-files -s 'b c' | cut -d' ' -f1)" 100755
check "symlink is kept" eq "$(git ls-files -s link | cut -d' ' -f1)" 120000
check "the fixes are reported" grep -q 'fixed b c' "$T/out"
git commit -qm one

printf '#!/bin/bash\necho staged  \n' >'b c'
git add 'b c'
printf '#!/bin/bash\necho staged  \necho unstaged\n' >'b c'
check "partly staged file passes" lint
check "unstaged line stays out of the index" eq "$(git show ':b c')" "$(printf '#!/bin/bash\necho staged')"
check "unstaged line survives in the working file" grep -qx 'echo unstaged' 'b c'
git add -A
git commit -qm two

git rm -q c.py
check "a deletion alone passes" lint
git commit -qm three
printf '#!/bin/bash\nif true; then\n' >bad
git add bad
check "an unfixable error blocks" not lint
check "and names the file" grep -q '^bad:' "$T/out"
git rm -qf bad
printf '{,}\n' >bad.json
git add bad.json
check "broken JSON blocks" not lint
git rm -qf bad.json
printf 'only an unstaged problem {' >unstaged.json
check "unstaged files are not checked" lint
mkdir -p .github/workflows
printf 'on: push\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - run: echo hi\n' >.github/workflows/ok.yml
git add .github
check "a valid workflow passes" lint
printf 'on: push\njobs:\n  a:\n    steps:\n      - run: echo hi\n' >.github/workflows/bad.yml
git add .github
check "a broken workflow blocks" not lint
git rm -qf .github/workflows/bad.yml
printf '#!/bin/zsh\nif true; then\n  echo hi\nfi\n' >z.zsh
printf '#!/bin/bash\nif true; then\n  echo hi\nfi\n' >s.sh
git add z.zsh s.sh
check "shell files pass" lint
check "bash is formatted" eq "$(git show :s.sh | sed -n 3p)" "    echo hi"
check "zsh is formatted" eq "$(git show :z.zsh | sed -n 3p)" "    echo hi"
check "nothing was stashed" eq "$(git stash list)" ""

if command -v just >/dev/null 2>&1; then
    fresh
    check "just install enables the hook" just install
    check "a second install changes nothing" bash -c 'just install | grep -q already && [ "$(git config --local --get-all include.path | wc -l)" -eq 1 ]'
    printf 'if true\necho hi\nend\n' >a.fish
    git add a.fish
    git commit -qm hook >/dev/null 2>&1
    check "git commit autofixes" eq "$(git show HEAD:a.fish | sed -n 2p)" "    echo hi"
    printf 'if true\necho all\nend\n' >a.fish
    git commit -qam all >/dev/null 2>&1
    check "git commit -a autofixes" eq "$(git show HEAD:a.fish | sed -n 2p)" "    echo all"
    check "and leaves the tree clean" eq "$(git status --porcelain)" ""
    printf 'if true\necho path\nend\n' >a.fish
    git commit -qm path a.fish >"$T/out" 2>&1
    check "git commit <path> autofixes" eq "$(git show HEAD:a.fish | sed -n 2p)" "    echo path"
    check "and says to re-add the file" grep -q "git add a.fish" "$T/out"
    git worktree add -q "$T/wt" -b wt
    cd "$T/wt" || exit 1
    printf '{,}\n' >bad.json
    git add bad.json
    check "the hook blocks in a second worktree" not git commit -qm bad
    git reset -q
    rm bad.json
    git rm -q Justfile
    git commit -qm nojust >/dev/null 2>&1
    printf '{,}\n' >bad.json
    git add bad.json
    check "a branch without the recipe is unaffected" git commit -qm old
    cd "$T" || exit 1
else
    echo "skip: just is not installed, so the hook itself is not exercised"
fi
exit $fail
