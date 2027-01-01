#!/bin/bash
# Static checks over every tracked file; nothing is executed. Shell: shellcheck errors (bash, sh)
# and a syntax parse (zsh, fish). Python: compiles. Config: JSON, TOML and YAML parse. Workflows:
# actionlint, where it is installed. Files are found through git, so a new one is covered with no
# edit here. Usage: bash tests/static-checks.sh
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
report() { # <name> <count> <exit code> <output file>
  if [ "$3" -eq 0 ] && [ "$2" -gt 0 ]; then printf 'ok: %s (%s files)\n' "$1" "$2"
  else printf 'FAIL: %s (%s files)\n' "$1" "$2"; cat "$4"; fail=1; fi
}

bash_files=(); zsh_files=(); fish_files=(); py_files=(); json_files=(); toml_files=(); yaml_files=()
while IFS= read -r -d '' f; do
  [ -f "$f" ] && [ ! -L "$f" ] || continue
  case "$f" in
    files/vscode/*.json) continue ;; # JSON with comments, as VS Code reads it
    *.json) json_files+=("$f"); continue ;;
    *.toml) toml_files+=("$f"); continue ;;
    *.yml|*.yaml) yaml_files+=("$f"); continue ;;
    *.fish) fish_files+=("$f"); continue ;;
    *.py) py_files+=("$f"); continue ;;
  esac
  IFS= read -r first 2>/dev/null < <(head -c 100 "$f" | tr -d '\0') || true
  case "$first" in
    '#!'*zsh*) zsh_files+=("$f") ;;
    '#!'*bash*|'#!/bin/sh'*) bash_files+=("$f") ;;
    '#!'*python3*) py_files+=("$f") ;;
  esac
done < <(git ls-files -z)

# each <command...> -- <files...>: run the command once per file, non-zero if any run fails.
each() {
  local cmd=() rc=0 f
  while [ "$1" != -- ]; do cmd+=("$1"); shift; done; shift
  for f in "$@"; do "${cmd[@]}" "$f" || { printf '  in %s\n' "$f"; rc=1; }; done
  return $rc
}

shellcheck -S error -f gcc "${bash_files[@]}" >"$T/o" 2>&1; report "shellcheck errors" "${#bash_files[@]}" $? "$T/o"
each zsh -n -- "${zsh_files[@]}" >"$T/o" 2>&1; report "zsh syntax" "${#zsh_files[@]}" $? "$T/o"
each fish --no-config -n -- "${fish_files[@]}" >"$T/o" 2>&1; report "fish syntax" "${#fish_files[@]}" $? "$T/o"
each jq empty -- "${json_files[@]}" >"$T/o" 2>&1; report "JSON parses" "${#json_files[@]}" $? "$T/o"
each yq e 'true' -- "${yaml_files[@]}" >"$T/o" 2>&1; report "YAML parses" "${#yaml_files[@]}" $? "$T/o"
python3 -I - "${toml_files[@]}" >"$T/o" 2>&1 <<'PY'
import sys, tomllib
bad = 0
for p in sys.argv[1:]:
    try:
        with open(p, "rb") as f: tomllib.load(f)
    except Exception as e: print(f"  {p}: {e}"); bad = 1
sys.exit(bad)
PY
report "TOML parses" "${#toml_files[@]}" $? "$T/o"
python3 -I - "${py_files[@]}" >"$T/o" 2>&1 <<'PY'
import sys
bad = 0
for p in sys.argv[1:]:
    try:
        with open(p, "rb") as f: compile(f.read(), p, "exec")
    except Exception as e: print(f"  {p}: {e}"); bad = 1
sys.exit(bad)
PY
report "Python compiles" "${#py_files[@]}" $? "$T/o"
if command -v actionlint >/dev/null 2>&1; then
  actionlint >"$T/o" 2>&1; report "actionlint" 1 $? "$T/o"
else
  echo "skip: actionlint is not installed"
fi
exit $fail
