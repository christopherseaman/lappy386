#!/bin/bash
# setup-cli.sh — user-level CLI/dev layer:
# the starship prompt and toolchains (asdf and Node, uv and its default Python, yt-dlp, deno, codex, cf).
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
# The yt-dlp and Deno step needs uv, so setup stops here without it.
step "Starship, uv, Python $PYTHON_VERSION" base_tools || command -v uv >/dev/null 2>&1

## yt-dlp and Deno, the JavaScript runtime yt-dlp needs for YouTube. Both come from PyPI
## through uv on every host; --upgrade keeps them current on each run.
install_media_tool() {
  local executable=$1 requirement=$2 tool_dir bin_dir launcher
  tool_dir=$(uv tool dir) && bin_dir=$(uv tool dir --bin) || return 1
  launcher="$bin_dir/$executable"
  # uv refuses to install over its own orphaned launcher after a tool environment disappears.
  if [[ -L "$launcher" && ! -e "$launcher" &&
        $(readlink "$launcher") == "$tool_dir/$executable/bin/$executable" ]]; then
    unlink "$launcher" || return 1
  fi
  uv tool install --quiet --upgrade "$requirement"
}
media_tools() {
  install_media_tool deno deno \
    && install_media_tool yt-dlp "yt-dlp[default]" \
    && mkdir -p ~/.config/yt-dlp && cp artifacts/dot-config-yt-dlp ~/.config/yt-dlp/config
}
step "yt-dlp, Deno" media_tools || true

## asdf and Node LTS: the only Node on every host, except hypercube images, which bring their own
node_tools() {
  local arch os tag node
  if ! command -v asdf >/dev/null 2>&1; then
    case "$(uname -m)" in x86_64) arch=amd64 ;; *) arch=arm64 ;; esac
    os="$(uname -s | tr '[:upper:]' '[:lower:]')"
    tag="$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/asdf-vm/asdf/releases/latest)"
    tag="${tag##*/}"
    curl -fsSL "https://github.com/asdf-vm/asdf/releases/download/$tag/asdf-$tag-$os-$arch.tar.gz" \
      | tar -xz -C "$HOME/.local/bin" asdf || return 1
  fi
  asdf plugin list 2>/dev/null | grep -qx nodejs || asdf plugin add nodejs || return 1
  [ ! -f /etc/hypercube ] || return 0
  # Newest LTS from nodejs.org. asdf's own "lts" name stops at Node 24 and never updates once installed.
  node=$(curl -fsSL https://nodejs.org/dist/index.tab | awk -F'\t' 'NR > 1 && $10 ~ /[A-Za-z]/ && !v { v = substr($1, 2) } END { print v }')
  [ -n "$node" ] && asdf install nodejs "$node" && asdf set -u nodejs "$node" || return 1
  # asdf replaces nvm, and the dotfiles no longer load it.
  rm -rf "$HOME/.nvm"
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

## Cloudflare CLI (cf), published only on npm. The ~/.local prefix keeps it
## when asdf switches Node versions. The same command installs and updates.
if command -v npm >/dev/null 2>&1; then
  step "Cloudflare CLI" npm install --global --prefix "$HOME/.local" cf@latest || true
else
  echo "Cloudflare CLI: skipped (no npm on PATH)"
fi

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
