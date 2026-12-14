# Gaia remote planner (squad docs/runbooks/remote-planner.md, v0.7.21): Claude in the personal
# context with the `squad` MCP server pointed at Gaia on tims-macbook-pro over the tailnet. The
# planner token is resolved from Pulumi ESC at launch and lives only in this claude process's
# environment; it is never written to disk or into the shared MCP config.
function claude-gaia-remote --wraps claude --description 'claude (personal) submitting to Gaia on tims-macbook-pro'
    set -l label (string replace -r '\..*$' '' (hostname -s))
    set -l tok (pulumi env get exxo/gaia/tfo remotePlanner.$label.token --value string --show-secrets 2>/dev/null)
    if test -z "$tok"
        echo "claude-gaia-remote: no token at exxo/gaia/tfo remotePlanner.$label.token (mint it on tims-macbook-pro: just -f deploy/ops.Justfile remote-planner-token $label; and check `pulumi whoami`)" >&2
        return 1
    end
    GAIA_REMOTE_TOKEN=$tok claude --mcp-config "$HOME/.config/gaia/remote-planner.mcp.json" $argv
end
