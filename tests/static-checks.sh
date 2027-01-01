#!/bin/bash
# Static checks over every tracked file; nothing is executed. Shell: shellcheck errors (bash, sh)
# and a syntax parse (zsh, fish). Python: compiles, and ruff. Config: JSON, TOML and YAML parse.
# Layout: shfmt, fish_indent, trailing whitespace. Workflows: actionlint. Files are found through git, so a new one is covered with no edit here. With <dir>, checks the files under
# it instead (scripts/lint-staged passes a copy of the staged files).
# Usage: bash tests/static-checks.sh [dir]
set -uo pipefail
if [ $# -gt 0 ]; then
    cd "$1" || exit 1
    partial=1
    list() { find . \( -type f -o -type l \) -print0 | while IFS= read -r -d '' p; do printf '%s\0' "${p#./}"; done; }
else
    cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
    partial=0
    list() { git ls-files -z; }
fi
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail=0
# run <name> <command> <files...>: pass if the command does. No files at all is a failure on a full
# run (the discovery broke) and nothing to do on a partial one.
run() {
    local name="$1" cmd="$2"; shift 2
    if [ $# -eq 0 ]; then
        [ $partial = 1 ] && return
        printf 'FAIL: %s (no files found)\n' "$name"
        fail=1; return
    fi
    if $cmd "$@" >"$T/o" 2>&1; then
        printf 'ok: %s (%s files)\n' "$name" "$#"
    else
        printf 'FAIL: %s (%s files)\n' "$name" "$#"
        cat "$T/o"
        fail=1
    fi
}

bash_files=()
zsh_files=()
fish_files=()
py_files=()
json_files=()
toml_files=()
yaml_files=()
workflow_files=()
while IFS= read -r -d '' f; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    case "$f" in
        files/vscode/*.json) continue ;; # JSON with comments, as VS Code reads it
        *.json)
            json_files+=("$f"); continue
            ;;
        *.toml)
            toml_files+=("$f"); continue
            ;;
        .github/workflows/*.yml | .github/workflows/*.yaml)
            workflow_files+=("$f")
            yaml_files+=("$f"); continue
            ;;
        *.yml | *.yaml)
            yaml_files+=("$f"); continue
            ;;
        *.fish)
            fish_files+=("$f"); continue
            ;;
        *.py)
            py_files+=("$f"); continue
            ;;
    esac
    IFS= read -r first 2>/dev/null < <(head -c 100 "$f" | LC_ALL=C tr -d '\0') || true
    case "$first" in
        '#!'*zsh*) zsh_files+=("$f") ;;
        '#!'*bash* | '#!/bin/sh'*) bash_files+=("$f") ;;
        '#!'*python3*) py_files+=("$f") ;;
    esac
done < <(list)

# each <command...> -- <files...>: run the command once per file, non-zero if any run fails.
each() {
    local cmd=() rc=0 f
    while [ "$1" != -- ]; do
        cmd+=("$1"); shift
    done; shift
    for f in "$@"; do "${cmd[@]}" "$f" || {
        printf '  in %s\n' "$f"
        rc=1
    }; done
    return $rc
}
zsh_syntax() { each zsh -n -- "$@"; }
fish_syntax() { each fish --no-config -n -- "$@"; }
json_parses() { each jq empty -- "$@"; }
yaml_parses() { each yq e true -- "$@"; }
toml_parses() {
    python3 -I -c '
import sys, tomllib
bad = 0
for p in sys.argv[1:]:
    try:
        with open(p, "rb") as f: tomllib.load(f)
    except Exception as e: print(f"  {p}: {e}"); bad = 1
sys.exit(bad)' "$@"
}
python_compiles() {
    python3 -I -c '
import sys
bad = 0
for p in sys.argv[1:]:
    try:
        with open(p, "rb") as f: compile(f.read(), p, "exec")
    except Exception as e: print(f"  {p}: {e}"); bad = 1
sys.exit(bad)' "$@"
}
trailing_space() { ! LC_ALL=C grep -nE '[[:blank:]]+$' /dev/null "$@"; }

run "shellcheck errors" "shellcheck -S error -f gcc" ${bash_files[@]+"${bash_files[@]}"}
# The same flags as scripts/lint-staged.
run "shfmt" "shfmt -i 4 -ci -bn -d" ${bash_files[@]+"${bash_files[@]}"} ${zsh_files[@]+"${zsh_files[@]}"}
run "zsh syntax" zsh_syntax ${zsh_files[@]+"${zsh_files[@]}"}
run "fish syntax" fish_syntax ${fish_files[@]+"${fish_files[@]}"}
run "fish_indent" "fish_indent --check" ${fish_files[@]+"${fish_files[@]}"}
run "JSON parses" json_parses ${json_files[@]+"${json_files[@]}"}
run "YAML parses" yaml_parses ${yaml_files[@]+"${yaml_files[@]}"}
run "TOML parses" toml_parses ${toml_files[@]+"${toml_files[@]}"}
run "Python compiles" python_compiles ${py_files[@]+"${py_files[@]}"}
# The same rules as scripts/lint-staged, so CI rejects nothing the hook would have let through.
run "ruff" "ruff check --quiet --isolated --no-cache --select E401,E9,F,I" ${py_files[@]+"${py_files[@]}"}
run "trailing whitespace" trailing_space ${bash_files[@]+"${bash_files[@]}"} ${zsh_files[@]+"${zsh_files[@]}"} \
    ${fish_files[@]+"${fish_files[@]}"} ${py_files[@]+"${py_files[@]}"} ${json_files[@]+"${json_files[@]}"} \
    ${toml_files[@]+"${toml_files[@]}"} ${yaml_files[@]+"${yaml_files[@]}"}
run "actionlint" actionlint ${workflow_files[@]+"${workflow_files[@]}"}
exit $fail
