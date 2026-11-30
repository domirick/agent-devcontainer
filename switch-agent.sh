#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

SELECTED_AGENT="${1:-}"

if [ -z "$SELECTED_AGENT" ]; then
    echo "============================================================"
    echo "       AI Agent DevContainer Profile Switcher"
    echo "============================================================"
    echo " 1) Google Gemini CLI       (@google/gemini-cli)"
    echo " 2) GitHub Copilot CLI      (@github/copilot)"
    echo " 3) OpenCode CLI            (opencode-ai)"
    echo " 4) Anthropic Claude Code   (@anthropic-ai/claude-code)"
    echo "============================================================"
    read -r -p "Select agent profile [1-4]: " choice
    case "$choice" in
        1) SELECTED_AGENT="gemini" ;;
        2) SELECTED_AGENT="copilot" ;;
        3) SELECTED_AGENT="opencode" ;;
        4) SELECTED_AGENT="claude" ;;
        *)
            echo "Invalid selection. Exiting." >&2
            exit 1
            ;;
    esac
fi

# Normalize
SELECTED_AGENT="$(echo "$SELECTED_AGENT" | tr '[:upper:]' '[:lower:]')"

case "$SELECTED_AGENT" in
    gemini|copilot|opencode|claude)
        ;;
    *)
        echo "Error: Unknown agent '$SELECTED_AGENT'. Allowed: gemini, copilot, opencode, claude" >&2
        exit 1
        ;;
esac

echo ">>> Switching active sandbox profile to: $SELECTED_AGENT"

# 1. Update .env file
ENV_FILE="$SCRIPT_DIR/.env"
if [ ! -f "$ENV_FILE" ]; then
    cp "$SCRIPT_DIR/.env.example" "$ENV_FILE"
fi

if grep -q "^AGENT_CLI=" "$ENV_FILE"; then
    TMP_ENV="$(mktemp)"
    sed "s/^AGENT_CLI=.*/AGENT_CLI=$SELECTED_AGENT/" "$ENV_FILE" > "$TMP_ENV"
    mv "$TMP_ENV" "$ENV_FILE"
else
    echo "AGENT_CLI=$SELECTED_AGENT" >> "$ENV_FILE"
fi

# 2. Update active devcontainer.json configuration
#    Rewrite relative paths from .devcontainer/<agent>/ to .devcontainer/
DEVCONTAINER_SOURCE="$SCRIPT_DIR/.devcontainer/$SELECTED_AGENT/devcontainer.json"
DEVCONTAINER_TARGET="$SCRIPT_DIR/.devcontainer/devcontainer.json"

if [ -f "$DEVCONTAINER_SOURCE" ]; then
    sed \
        -e 's|"dockerfile": "../Dockerfile"|"dockerfile": "Dockerfile"|g' \
        -e 's|"context": ".."|"context": "."|g' \
        "$DEVCONTAINER_SOURCE" > "$DEVCONTAINER_TARGET"
    echo ">>> Updated .devcontainer/devcontainer.json with $SELECTED_AGENT profile."
else
    echo "Error: Profile config not found at $DEVCONTAINER_SOURCE" >&2
    exit 1
fi

echo ""
echo "============================================================"
echo " ✓ Active Agent Profile switched to: $SELECTED_AGENT"
echo "============================================================"
echo "Next steps:"
echo " • In VS Code: Press F1 (or Ctrl+Shift+P) and run:"
echo "   'Dev Containers: Rebuild Container'"
echo " • In Terminal / Docker Compose:"
echo "   docker compose build --no-cache"
echo "   docker compose up -d"
echo "   docker compose exec -u node agent-sandbox bash"
echo "============================================================"
