# Starting from $HOME makes Claude ask to trust the ENTIRE home directory — a
# huge, mostly irrelevant trust scope granted in one keystroke — and starting
# in a context dir treats config state as a workspace. Both are redirected into
# ~/claude, the default working directory: small, purpose-made, and a sane
# thing to trust. Any real working directory is left alone — an explicit `cd`
# into a project is the whole point. pushd/popd so the caller's shell comes
# back to where it started.
# All arguments after the context dir pass straight through, so
# `claude-exxo --model fable --effort medium -p ...` works as if calling claude
# directly. Those flags are session-scoped and never touch settings.json; the
# in-session `/model` and `/effort` DO write your default, which is a habit to
# avoid rather than something to guard against — a rewrite shows up in
# `git diff` on files/claude/settings.json and is reverted there.
function __claude_ctx --description 'Run claude in a per-account config context'
    set -l dir $argv[1] # context dir, or "" for the default ~/.claude
    set -e argv[1]
    # Per-session variables Claude Code exports into every command it runs
    # (CLAUDECODE, CLAUDE_CODE_ENTRYPOINT, the messaging socket and token...)
    # describe the session that exported them, never the one being launched:
    # inherited, they make an interactive session behave as a headless child and
    # leak that session's token. The canonical list is read, not copied; a missing
    # list is an error, not a launch with the leak (6 Dec 2026). Checked before the
    # pushd below so a failure leaves the caller where it was.
    set -l list $HOME/.config/claude-kickoff/session-env.list
    set -q CLAUDE_SESSION_ENV_LIST; and set list $CLAUDE_SESSION_ENV_LIST
    if not test -r $list
        echo "claude wrapper: cannot read the session env list $list (stow src/.config/claude-kickoff)" >&2
        return 1
    end
    set -l session_scrub
    for v in (string match -rv '^\s*(#|$)' <$list)
        set -a session_scrub -u $v
    end
    set -l home (path resolve $HOME)
    set -l here (path resolve .)
    set -l ctx_dirs $home/.claude-personal $home/.claude-reserve $home/.claude-exxo $home/.claude-exxo-personal $home/.claude-exxo-openrouter
    set -l jumped 0
    if test "$here" = "$home"; or contains -- "$here" $ctx_dirs
        mkdir -p $home/claude
        pushd $home/claude
        set jumped 1
    end
    # The exxo-openrouter overlay env is inherited by anything a overlay session
    # spawns; every other context must not see it, so it is unset for the
    # launched process only. The openrouter wrapper is left untouched.
    set -l scrub
    if test "$dir" != "$HOME/.claude-exxo-openrouter"
        for v in ANTHROPIC_BASE_URL ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_HAIKU_MODEL ANTHROPIC_DEFAULT_FABLE_MODEL CLAUDE_CODE_SUBAGENT_MODEL
            set -a scrub -u $v
        end
    end
    if test -n "$dir"
        env $scrub $session_scrub CLAUDE_CONFIG_DIR=$dir claude $argv
    else
        # The retired default ~/.claude has no claude-sync settings.json, so the
        # task-tool flag (settings.shared.json env elsewhere) is set here.
        # env options (-u) must precede NAME=value operands; after one, env reads -u as the command.
        env $scrub $session_scrub -u CLAUDE_CONFIG_DIR CLAUDE_CODE_ENABLE_TODO_TOOLS=1 claude $argv
    end
    set -l st $status
    test $jumped -eq 1; and popd
    return $st
end
