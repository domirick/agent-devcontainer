#!/bin/bash
set -e

# Hardening: Prevent untrusted git repositories from executing hooks
git config --global --add safe.directory /workspace 2>/dev/null || true
git config --global core.hooksPath /dev/null 2>/dev/null || true

# Setup basic git author if not already configured
if [ -z "$(git config --global user.name)" ]; then
    git config --global user.name "Agent Developer"
    git config --global user.email "developer@agent-devcontainer.local"
fi

AGENT="${AGENT_CLI:-gemini}"

echo "============================================================"
echo " 🛡️  Isolated AI Agent Container for Development"
echo "============================================================"
echo " Active Agent CLI: $AGENT"
echo " User: $(whoami) (Non-root, UID $(id -u))"
echo " Firewall: ${ENABLE_FIREWALL:-true}"
echo "============================================================"

case "$AGENT" in
    gemini)
        echo " 🤖 Google Gemini CLI is active."
        echo "    Run: gemini"
        echo "    Tip: Authenticate using 'gemini' or supply GEMINI_API_KEY in .env"
        ;;
    copilot)
        echo " 🤖 GitHub Copilot CLI is active."
        echo "    Run: copilot"
        echo "    Tip: Authenticate using 'copilot auth' or supply GITHUB_TOKEN in .env"
        ;;
    opencode)
        echo " 🤖 OpenCode CLI is active."
        echo "    Run: opencode"
        echo "    Tip: Run 'opencode auth login' or supply your provider API keys"
        ;;
    claude)
        echo " 🤖 Anthropic Claude Code is active."
        echo "    Run: claude"
        echo "    Tip: Authenticate interactively via 'claude' (OAuth) or supply ANTHROPIC_API_KEY in .env"
        # Ensure persistence through agent-config volume
        mkdir -p /home/node/.config/claude
        ln -sfn /home/node/.config/claude /home/node/.claude 2>/dev/null || true
        ;;
    *)
        echo " ⚠️ Unknown agent: $AGENT"
        ;;
esac

echo "============================================================"
echo " Security features active:"
echo "  ✓ Strict single-agent container profile"
echo "  ✓ No host Docker socket mounted"
echo "  ✓ Read-only system binaries & non-root user execution"
echo "  ✓ Git hook execution disabled (core.hooksPath=/dev/null)"
echo "  ✓ Outbound network restricted to approved agent domains"
echo "============================================================"
