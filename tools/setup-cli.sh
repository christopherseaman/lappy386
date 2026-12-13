#!/bin/bash
# setup-cli.sh — user-level CLI/dev layer:
# the starship prompt and on-demand toolchains (asdf, uv and its default Python, codex).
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
# Default Python: --default puts python, python3 and python3.x in ~/.local/bin for the shell,
# --upgrade keeps the patch release current, and the global pin makes uv itself (uv run,
# uv venv) pick the same version outside projects that require another one.
PYTHON_VERSION=3.14
uv python install --quiet --preview-features python-install-default --default --upgrade "$PYTHON_VERSION" \
  && uv python pin --quiet --global "$PYTHON_VERSION" \
  || echo "uv: default Python $PYTHON_VERSION setup failed" >&2

## asdf (Node version manager; installs the manager and its nodejs plugin only, Node itself
## comes on demand with `asdf install nodejs lts && asdf set -u nodejs lts`)
if ! command -v asdf >/dev/null 2>&1; then
  case "$(uname -m)" in x86_64) asdf_arch=amd64 ;; *) asdf_arch=arm64 ;; esac
  asdf_os="$(uname -s | tr '[:upper:]' '[:lower:]')"
  asdf_tag="$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/asdf-vm/asdf/releases/latest)"
  asdf_tag="${asdf_tag##*/}"
  curl -fsSL "https://github.com/asdf-vm/asdf/releases/download/$asdf_tag/asdf-$asdf_tag-$asdf_os-$asdf_arch.tar.gz" \
    | tar -xz -C "$HOME/.local/bin" asdf \
    || echo "asdf install failed; continuing setup." >&2
fi
if command -v asdf >/dev/null 2>&1 && ! asdf plugin list 2>/dev/null | grep -qx nodejs; then
  asdf plugin add nodejs >/dev/null || echo "asdf: nodejs plugin install failed" >&2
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
