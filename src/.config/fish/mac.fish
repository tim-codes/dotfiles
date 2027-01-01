source ~/.config/fish/common.fish

# macOS 27 blocks reads of another app's data, so `op` cannot read 1Password's
# settings, takes "Integrate with 1Password CLI" as off and reports "No accounts
# configured". This is op's own override; approvals still go through the app.
set -gx OP_BIOMETRIC_UNLOCK_ENABLED true

# gcloud: puts the SDK's own bin on PATH.
# Anchored on brew's share/ symlink rather than the Caskroom: the cask was
# renamed google-cloud-sdk -> gcloud-cli, and the old path silently stopped
# matching, so this never loaded. share/ survives the rename, and checking both
# prefixes covers Apple Silicon and Intel.
#
# This used to `source $gcloud_sdk/path.fish.inc`. That file does exactly one
# thing — prepend $sdk/bin to PATH — but arrives at the path by readlink'ing
# itself, sed'ing off the basename, then cd'ing in and back out to canonicalise
# symlinks. Those two cd's each fired the --on-variable PWD nvm hook from
# common.fish, ~300ms apiece, which is why this one line profiled at 603ms of a
# 1356ms startup. That hook is cheap now, but the round-trip still buys nothing:
# the bin dir is static per machine, so name it directly. Revisit if the SDK
# ever starts exporting variables here as well as PATH — as of this writing the
# whole file is one `set -gx PATH`.
for gcloud_sdk in /opt/homebrew/share/google-cloud-sdk /usr/local/share/google-cloud-sdk
    if test -d $gcloud_sdk/bin
        add_to_path $gcloud_sdk/bin
        break
    end
end

# AWS CLI completions
if type -q aws
    complete -c aws -f -a "(aws_completer)"
end

# fish aliases to mimic bash `which`
alias which="type -p"
alias where="type -a"

# Claude Desktop per account (separate Electron user-data dirs; default "Claude" dir retired).
# --user-data-dir only isolates the DESKTOP app's state; Claude Code sessions
# inside it resolve their own context from CLAUDE_CONFIG_DIR, which `open`
# must inject via --env (LaunchServices does not inherit the shell env).
alias claude-d-personal='open -na "Claude" --env CLAUDE_CONFIG_DIR="$HOME/.claude-personal" --args --user-data-dir="$HOME/Library/Application Support/Claude-Personal"'
# The reserve context (second personal subscription, fully separate state).
alias claude-d-reserve='open -na "Claude" --env CLAUDE_CONFIG_DIR="$HOME/.claude-reserve" --args --user-data-dir="$HOME/Library/Application Support/Claude-Reserve"'
alias claude-d-exxo='open -na "Claude" --env CLAUDE_CONFIG_DIR="$HOME/.claude-exxo" --args --user-data-dir="$HOME/Library/Application Support/Claude-Exxo"'
# The exxo overlay on the personal subscription (see claude-exxo-personal in
# common.fish). Own desktop user-data dir, so the in-app session picker won't
# show exxo-desktop sessions — resume across the two profiles via the CLI,
# which reads the shared projects/ dir.
alias claude-d-exxo-personal='open -na "Claude" --env CLAUDE_CONFIG_DIR="$HOME/.claude-exxo-personal" --args --user-data-dir="$HOME/Library/Application Support/Claude-ExxoPersonal"'
# Escape hatch: default desktop dir AND default ~/.claude context — using it
# recreates both retired dirs from scratch. Session working dir is picked
# in-app (open cannot set it); prefer ~/claude there.
alias claude-d-default='open -na "Claude"'

set -x PATH $PATH "/Applications/Alacritty.app/Contents/MacOS"
set -x PATH $PATH "/Applications/Sublime Text.app/Contents/SharedSupport/bin"
set -x PATH $PATH "$HOME/Library/Application Support/Jetbrains/Toolbox/scripts"

# OrbStack docker CLI (its installer only wires ~/.zprofile, see there)
source ~/.orbstack/shell/init2.fish 2>/dev/null || :

# Homelab integration functions (mbp-claude, ...) — that repo owns machines'
# roles and inter-host wiring, this repo owns $HOME, so homelab keeps the
# content and dotfiles owns the single line that loads it. See ADR-012 in
# ~/dev/homelab/docs/adr/. Absent on machines with no homelab clone.
for f in $HOME/dev/homelab/projects/*/files/fish/*.fish
    test -f $f; and source $f
end

# fit the Ghostty quick terminal to its current screen (run from inside it).
# mac-only: ghostty-fit drives the window through System Events.
alias gz="ghostty-fit"
