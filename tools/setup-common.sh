#!/bin/bash
set -euo pipefail

## User CLI layer (starship, asdf, uv, codex)
./setup-cli.sh
export PATH="$HOME/.local/bin:$PATH"
. ./step.sh

## Shell dotfiles (bash and zsh on every OS)
mkdir -p ~/.local/bin ~/.config
cat artifacts/dot-bashrc  >~/.bashrc
cat artifacts/dot-aliases >~/.aliases
cat artifacts/dot-tmux.conf >~/.tmux.conf
cat artifacts/dot-zshrc   >~/.zshrc
# `ssh host <command>` reads only .zshenv. Installers such as rustup write there too, so append.
zshenv_path='export PATH="$HOME/.local/bin:$HOME/.asdf/shims:$PATH"'
grep -Fqx "$zshenv_path" ~/.zshenv 2>/dev/null || echo "$zshenv_path" >>~/.zshenv
cp artifacts/tmux-zen.sh ~/.local/bin/tmux-zen.sh && chmod +x ~/.local/bin/tmux-zen.sh
cp artifacts/starship.toml artifacts/starship.toml.mobile ~/.config/

# Extend the profile Bash already reads, preserving its environment setup.
bash_login_profile="$HOME/.profile"
for candidate in .bash_profile .bash_login .profile; do
  if [ -r "$HOME/$candidate" ]; then
    bash_login_profile="$HOME/$candidate"
    break
  fi
done
if ! grep -Fqx '# lappy386: load interactive Bash settings' "$bash_login_profile" 2>/dev/null; then
  cat >>"$bash_login_profile" <<'EOF'

# lappy386: load interactive Bash settings
if [ -n "${BASH_VERSION:-}" ] && [ "${LAPPY386_BASHRC_LOADED:-}" != 1 ] && [ -r "$HOME/.bashrc" ]; then
  . "$HOME/.bashrc"
fi
EOF
fi

## Git defaults
git config --global user.name "Christopher Seaman"
git config --global user.email "86775+christopherseaman@users.noreply.github.com"
git config --global --replace-all --bool push.autoSetupRemote true
git config --global init.defaultBranch main
git config --global pull.rebase false

## SSH: key and config on every host; authorized_keys only where an ssh server is installed
mkdir -p ~/.ssh
chmod 0700 ~/.ssh
CLIENT_HOSTNAME=$(hostname)
CLIENT_KEY_PATH="$HOME/.ssh/client_key"
CLIENT_PUBKEY_PATH="$HOME/.ssh/client_key.pub"
PUBLIC_KEYS_DIR="artifacts/public_keys"
mkdir -p "$PUBLIC_KEYS_DIR"
if [ ! -f "$CLIENT_KEY_PATH" ] || [ ! -f "$CLIENT_PUBKEY_PATH" ]; then
  ssh-keygen -q -t ed25519 -f "$CLIENT_KEY_PATH" -N "" -C "$CLIENT_HOSTNAME"
  cp "$CLIENT_PUBKEY_PATH" "$PUBLIC_KEYS_DIR/$CLIENT_HOSTNAME.pub"
fi

cat artifacts/dot-ssh-config >~/.ssh/config
if [ ! -f /etc/hypercube ]; then
  : >~/.ssh/authorized_keys
  for f in "$PUBLIC_KEYS_DIR"/*.pub; do
    printf '%s\n' "$(<"$f")" >>~/.ssh/authorized_keys
  done
  chmod 0600 ~/.ssh/authorized_keys
fi

## DNS RESOLVER FOR HOME NETWORK
sudo mkdir -p /etc/resolver
echo "nameserver 10.1.0.1" | sudo tee /etc/resolver/home >/dev/null

## SUDOERS (hosts with /etc/hypercube manage sudo themselves)
if [ ! -f /etc/hypercube ]; then
  sudo cp artifacts/sudoers_nopasswd /etc/sudoers.d/sudoers_nopasswd
  sudo chmod 440 /etc/sudoers.d/sudoers_nopasswd
fi
echo "✅ Dotfiles, git, SSH"

## NVIM CONFIG
# Managed files overwrite their live copies; live-only files and lazy-lock.json stay.
NVIM_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
mkdir -p "$NVIM_DIR" && cp -R artifacts/dot-config-nvim/. "$NVIM_DIR/"
echo "✅ Neovim config"

## AGENT CLI'S (host-only: claude + ntn; codex is installed by setup-cli.sh)
agent_clis() {
  local rc=0
  if command -v claude &>/dev/null; then
    claude update || rc=1
  else
    curl -fsSL https://claude.ai/install.sh | bash || rc=1
  fi
  if command -v ntn &>/dev/null; then
    ntn update || rc=1
  else
    curl -fsSL https://ntn.dev | bash || rc=1
  fi
  return "$rc"
}
step "Claude Code, Notion CLI" agent_clis || true

## Agent plugins; model and runtime preferences remain user-managed.
./agents.sh plugins

## REMINDER
# tput fails without $TERM (cloud-init); the banner then prints without bold.
bold=$(tput bold 2>/dev/null || true)
plain=$(tput sgr0 2>/dev/null || true)
echo ""
echo "┌──────────────────────────────┐"
echo "│                              │"
if [[ "$OSTYPE" == "darwin"* ]]; then
  echo "│  Remember to ${bold}source .zshrc${plain}   │"
else
  echo "│  Remember to ${bold}exec zsh -l${plain}     │"
fi
if [[ -n "${RDP_PASSWORD:-}" ]]; then
  echo "│                              │"
  printf "│  RDP password: ${bold}%-13s${plain}│\n" "$RDP_PASSWORD"
fi
echo "│                              │"
echo "└──────────────────────────────┘"
echo ""
