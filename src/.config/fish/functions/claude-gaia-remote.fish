# Gaia remote planner (squad docs/runbooks/remote-planner.md, v0.7.21): Claude in the personal
# context on a Mac that is not the Gaia host. claude-sync writes the HTTP `squad` MCP entry there
# (files/claude/mcp.squad-remote.json: Gaia's /mcp on tims-macbook-pro over the tailnet, Bearer
# ${GAIA_REMOTE_TOKEN}). This launcher resolves that planner token from Pulumi ESC at launch and
# puts it only in this claude process's environment; it is never written to disk.
function claude-gaia-remote --wraps claude --description 'claude (personal) with the Gaia remote planner token'
    set -l label (string replace -r '\..*$' '' (hostname -s))
    set -l tok (pulumi env get exxo/gaia/tfo remotePlanner.$label.token --value string --show-secrets 2>/dev/null)
    if test -z "$tok"
        echo "claude-gaia-remote: no token at exxo/gaia/tfo remotePlanner.$label.token (mint it on tims-macbook-pro: just -f deploy/ops.Justfile remote-planner-token $label; check `pulumi whoami`)" >&2
        return 1
    end
    GAIA_REMOTE_TOKEN=$tok claude $argv
end
