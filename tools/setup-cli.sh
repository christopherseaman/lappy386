#!/bin/bash
# setup-cli.sh — user-level CLI/dev layer:
# the starship prompt and on-demand toolchains (nvm, uv, golang, codex).
#
# Runs as the invoking user with NO sudo — system packages (apt/brew) and host-only config
# (shell dotfiles, git identity, SSH, DNS, nvim, claude) are the caller's responsibility. Idempotent.
# Self-locating: cd's to its own directory, so it can be run from anywhere.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"
export PATH="$HOME/.local/bin:$PATH"
mkdir -p ~/.local/bin ~/.config

## Starship prompt (user-level install, no sudo)
if ! command -v starship >/dev/null 2>&1; then
  curl -sS https://starship.rs/install.sh | sh -s -- -y -b "$HOME/.local/bin" >/dev/null
fi

## uv (Python toolchain manager — provides/manages Python via `uv python install`)
if command -v uv >/dev/null 2>&1; then
  uv self update >/dev/null 2>&1 || true
else
  curl -LsSf https://astral.sh/uv/install.sh | sh -s -- --quiet
fi

## nvm (Node version manager — install manager only; node pulled on demand with `nvm install`)
export NVM_DIR="$HOME/.config/nvm"
if [ ! -s "$NVM_DIR/nvm.sh" ]; then
  mkdir -p "$NVM_DIR"
  curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/master/install.sh | bash >/dev/null
fi

## golang (user-level tarball to ~/.local/go, arch-aware; toolchain for on-demand builds)
GO_OS="linux"; [[ "${OSTYPE:-}" == darwin* ]] && GO_OS="darwin"
case "$(uname -m)" in
  x86_64|amd64) GO_ARCH="amd64" ;;
  aarch64|arm64) GO_ARCH="arm64" ;;
  *) GO_ARCH="" ;;
esac
if [ -n "$GO_ARCH" ]; then
  GO_VER="$(curl -fsSL 'https://go.dev/VERSION?m=text' 2>/dev/null | head -1 || true)"
  if [ -n "$GO_VER" ] && [ "$("$HOME/.local/go/bin/go" version 2>/dev/null | awk '{print $3}')" != "$GO_VER" ]; then
    if curl -fsSL "https://go.dev/dl/${GO_VER}.${GO_OS}-${GO_ARCH}.tar.gz" -o /tmp/go.tgz 2>/dev/null; then
      rm -rf "$HOME/.local/go"
      tar -C "$HOME/.local" -xzf /tmp/go.tgz || echo "Go: extract failed" >&2
      rm -f /tmp/go.tgz
    else
      echo "Go: download failed, skipping" >&2
    fi
  fi
  if [ -x "$HOME/.local/go/bin/go" ]; then
    ln -sf "$HOME/.local/go/bin/go" ~/.local/bin/go
    ln -sf "$HOME/.local/go/bin/gofmt" ~/.local/bin/gofmt
  fi
fi

## Codex CLI
CODEX_BIN="$HOME/.local/bin/codex"
if command -v codex >/dev/null 2>&1; then
  codex update || echo "Codex update failed; continuing with the existing installation." >&2
else
  # New installs use the project-standard user bin directory.
  curl -fsSL https://chatgpt.com/codex/install.sh | \
    CODEX_INSTALL_DIR="$HOME/.local/bin" CODEX_NON_INTERACTIVE=true sh >/dev/null 2>&1 \
    || echo "Codex install failed; continuing setup." >&2
fi
ACTIVE_CODEX="$(command -v codex 2>/dev/null || true)"
if [ -n "${ACTIVE_CODEX}" ] && [ "${ACTIVE_CODEX}" != "$CODEX_BIN" ]; then
  echo "Codex warning: active command is $ACTIVE_CODEX (not $CODEX_BIN)."
  echo "              Remove/replace that non-standard path if this is not intentional."
fi

## Global agent instructions
# Canonical source is a gist, not this repo — it governs every machine and project.
#   view: https://gist.github.com/christopherseaman/310a389a659acf37a6b13675a92a2438
#   edit: gh gist edit 310a389a659acf37a6b13675a92a2438 -f CLAUDE.md <file>
# Both tools receive the same document; harness-specific guidance belongs in its text.
INSTRUCTIONS_URL="https://gist.githubusercontent.com/christopherseaman/310a389a659acf37a6b13675a92a2438/raw/CLAUDE.md"
mkdir -p ~/.claude ~/.codex
instructions_tmp=$(mktemp)
if curl -fsSL "$INSTRUCTIONS_URL" -o "$instructions_tmp" && [ -s "$instructions_tmp" ]; then
  cp "$instructions_tmp" ~/.claude/CLAUDE.md
  cp "$instructions_tmp" ~/.codex/AGENTS.md
else
  echo "Agent instructions: fetch failed; existing files left untouched" >&2
fi
rm -f "$instructions_tmp"
