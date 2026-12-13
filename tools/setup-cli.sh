#!/bin/bash
# setup-cli.sh — user-level CLI/dev layer:
# the starship prompt and toolchains (asdf and Node, uv and its default Python, yt-dlp, deno, codex).
#
# Runs as the invoking user with NO sudo — system packages (apt/brew) and host-only config
# (shell dotfiles, git identity, SSH, DNS, nvim, claude) are the caller's responsibility. Idempotent.
# Self-locating: cd's to its own directory, so it can be run from anywhere.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"
export PATH="$HOME/.local/bin:$HOME/.asdf/shims:$PATH"
mkdir -p ~/.local/bin ~/.config

. ./step.sh

## Starship prompt, uv, and the default Python
# Default Python: --default puts python, python3 and python3.x in ~/.local/bin for the shell,
# --upgrade keeps the patch release current, and the global pin makes uv itself (uv run,
# uv venv) pick the same version outside projects that require another one.
PYTHON_VERSION=3.14
base_tools() {
  command -v starship >/dev/null 2>&1 \
    || curl -sS https://starship.rs/install.sh | sh -s -- -y -b "$HOME/.local/bin" || return 1
  if command -v uv >/dev/null 2>&1; then
    uv self update || true
  else
    curl -LsSf https://astral.sh/uv/install.sh | sh -s -- --quiet || return 1
  fi
  uv python install --quiet --preview-features python-install-default --default --upgrade "$PYTHON_VERSION" \
    && uv python pin --quiet --global "$PYTHON_VERSION"
}
# The later steps and the Neovim deploy need uv, so setup stops here without it.
step "Starship, uv, Python $PYTHON_VERSION" base_tools || command -v uv >/dev/null 2>&1

## yt-dlp and Deno, the JavaScript runtime yt-dlp needs for YouTube. Both come from PyPI
## through uv on every host; --upgrade keeps them current on each run.
media_tools() {
  uv tool install --quiet --upgrade deno \
    && uv tool install --quiet --upgrade "yt-dlp[default]" \
    && mkdir -p ~/.config/yt-dlp && cp artifacts/dot-config-yt-dlp ~/.config/yt-dlp/config
}
step "yt-dlp, Deno" media_tools || true

## asdf (Node version manager) and Node LTS
node_tools() {
  local arch os tag
  if ! command -v asdf >/dev/null 2>&1; then
    case "$(uname -m)" in x86_64) arch=amd64 ;; *) arch=arm64 ;; esac
    os="$(uname -s | tr '[:upper:]' '[:lower:]')"
    tag="$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/asdf-vm/asdf/releases/latest)"
    tag="${tag##*/}"
    curl -fsSL "https://github.com/asdf-vm/asdf/releases/download/$tag/asdf-$tag-$os-$arch.tar.gz" \
      | tar -xz -C "$HOME/.local/bin" asdf || return 1
  fi
  asdf plugin list 2>/dev/null | grep -qx nodejs || asdf plugin add nodejs || return 1
  # Hosts that already have a node keep it; hypercube images provide their own.
  [ -f /etc/hypercube ] || command -v node >/dev/null 2>&1 \
    || { asdf install nodejs lts && asdf set -u nodejs lts; }
}
step "asdf, Node" node_tools || true

## Codex CLI
codex_cli() {
  if command -v codex >/dev/null 2>&1; then
    codex update
  else
    # New installs use the project-standard user bin directory.
    curl -fsSL https://chatgpt.com/codex/install.sh \
      | CODEX_INSTALL_DIR="$HOME/.local/bin" CODEX_NON_INTERACTIVE=true sh
  fi
}
step "Codex CLI" codex_cli || true

## Global agent instructions
# Canonical source is a gist, not this repo — it governs every machine and project.
#   view: https://gist.github.com/christopherseaman/310a389a659acf37a6b13675a92a2438
#   edit: gh gist edit 310a389a659acf37a6b13675a92a2438 -f CLAUDE.md <file>
# Both tools receive the same document; harness-specific guidance belongs in its text.
INSTRUCTIONS_URL="https://gist.githubusercontent.com/christopherseaman/310a389a659acf37a6b13675a92a2438/raw/CLAUDE.md"
agent_instructions() {
  local tmp rc=0
  mkdir -p ~/.claude ~/.codex
  tmp=$(mktemp)
  # A failed fetch leaves the existing files untouched.
  if curl -fsSL "$INSTRUCTIONS_URL" -o "$tmp" && [ -s "$tmp" ]; then
    cp "$tmp" ~/.claude/CLAUDE.md && cp "$tmp" ~/.codex/AGENTS.md || rc=1
  else
    rc=1
  fi
  rm -f "$tmp"
  return "$rc"
}
step "Agent instructions" agent_instructions || true
