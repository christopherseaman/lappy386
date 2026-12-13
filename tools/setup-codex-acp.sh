#!/bin/bash
set -euo pipefail

export PATH="$HOME/.local/bin:$HOME/.asdf/shims:$PATH"

if ! command -v node >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then
    if ! command -v asdf >/dev/null 2>&1; then
        echo "Codex ACP: Node/npm unavailable; run setup-cli.sh to install asdf first." >&2
        exit 1
    fi
    asdf install nodejs lts
    asdf set -u nodejs lts
fi


CODEX_ACP_BIN="$HOME/.local/bin/codex-acp"
if [ -e "$CODEX_ACP_BIN" ] || [ -L "$CODEX_ACP_BIN" ]; then
    if [ -x "$CODEX_ACP_BIN" ] && VERSION="$("$CODEX_ACP_BIN" --version)"; then
        case "$VERSION" in
            '@agentclientprotocol/codex-acp '*)
                exit 0
                ;;
        esac
    fi
    echo "Codex ACP: refusing to overwrite conflicting or unhealthy $CODEX_ACP_BIN." >&2
    exit 1
fi

npm install --global --prefix "$HOME/.local" @agentclientprotocol/codex-acp@latest
"$CODEX_ACP_BIN" --version
