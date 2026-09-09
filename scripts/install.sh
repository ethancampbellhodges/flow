#!/bin/bash
# Builds flow-mcp, installs the skill, and registers the MCP server.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
SUPPORT="$HOME/Library/Application Support/Flow"
SKILLS="$HOME/.claude/skills"
BIN="$REPO/.build/release/flow-mcp"

echo "==> Building flow-mcp"
swift build -c release --package-path "$REPO"

echo "==> Installing the skill"
mkdir -p "$SKILLS"
rm -rf "$SKILLS/flow"
ln -s "$REPO/skill/flow" "$SKILLS/flow"
echo "    $SKILLS/flow -> $REPO/skill/flow"

echo "==> Writing the MCP config Flow.app hands to its own Claude session"
mkdir -p "$SUPPORT"
cat > "$SUPPORT/flow-mcp.json" <<JSON
{
  "mcpServers": {
    "flow": { "command": "$BIN", "args": [] }
  }
}
JSON
echo "    $SUPPORT/flow-mcp.json"

echo
echo "==> One step left. Register the server with your own Claude Code sessions:"
echo
echo "    claude mcp add flow --scope user -- \"$BIN\""
echo
echo "Then restart Claude Code and ask it to present a plan."
