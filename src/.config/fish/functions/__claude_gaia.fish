# Gaia remote planner (squad docs/runbooks/remote-planner.md, v0.7.21): Claude on a Mac that is
# not the Gaia host. claude-sync writes the HTTP `squad` MCP entry into every context there
# (files/claude/mcp.squad-remote.json: Gaia's /mcp on tims-macbook-pro over the tailnet, Bearer
# ${GAIA_REMOTE_TOKEN}). This launcher resolves that planner token from Pulumi ESC at launch and
# puts it only in this claude process's environment; it is never written to disk.
# Used by claude-gaia / claude-{personal,exxo,reserve}-gaia (common.fish).
function __claude_gaia --description 'Run claude in a context with the Gaia remote planner token'
    set -l dir $argv[1] # context dir, passed to __claude_ctx
    # The token's label is this Mac's tailnet name (e.g. tims-macbook-air), not `hostname -s`
    # (Tims-Air). GAIA_REMOTE_LABEL overrides.
    set -l label $GAIA_REMOTE_LABEL
    if test -z "$label"
        # The CLI may only exist inside the app bundle (no `tailscale` on PATH).
        set -l ts (command -s tailscale)
        test -z "$ts"; and test -x /Applications/Tailscale.app/Contents/MacOS/Tailscale; and set ts /Applications/Tailscale.app/Contents/MacOS/Tailscale
        if test -n "$ts"
            set label ($ts status --self --json 2>/dev/null | jq -r '.Self.DNSName // empty' | string replace -r '\..*$' '')
        end
    end
    if test -z "$label"
        echo "claude-gaia: cannot tell this Mac's tailnet name (is Tailscale running?); set GAIA_REMOTE_LABEL, e.g. tims-macbook-air" >&2
        return 1
    end
    set -l tok (pulumi env get exxo/gaia/tfo remotePlanner.$label.token --value string --show-secrets 2>/dev/null)
    if test -z "$tok"
        echo "claude-gaia: no token at exxo/gaia/tfo remotePlanner.$label.token (mint it on tims-macbook-pro: just -f deploy/ops.Justfile remote-planner-token $label; check `pulumi whoami`)" >&2
        return 1
    end
    GAIA_REMOTE_TOKEN=$tok __claude_ctx $dir $argv[2..-1]
end
