#!/bin/bash
set -euo pipefail

## User CLI layer (starship, asdf, uv, codex)
./setup-cli.sh
export PATH="$HOME/.local/bin:$PATH"

## Shell dotfiles (bash and zsh on every OS)
mkdir -p ~/.local/bin ~/.config
cat artifacts/dot-bashrc  >~/.bashrc
cat artifacts/dot-aliases >~/.aliases
cat artifacts/dot-tmux.conf >~/.tmux.conf
cat artifacts/dot-zshrc   >~/.zshrc
cp artifacts/tmux-zen.sh ~/.local/bin/tmux-zen.sh && chmod +x ~/.local/bin/tmux-zen.sh
cp artifacts/starship.toml ~/.config/starship.toml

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

## NVIM CONFIG
# hypercube hosts skip the Codex ACP adapter, the only step that installs Node (through asdf).
[ -f /etc/hypercube ] || ./setup-codex-acp.sh
# Runs on the default Python that setup-cli.sh installs through uv.
uv run --script ./deploy-nvim-config.py \
  artifacts/dot-config-nvim "${XDG_CONFIG_HOME:-$HOME/.config}/nvim" \
  "${XDG_STATE_HOME:-$HOME/.local/state}/nvim-config-backup"

## AGENT CLI'S (host-only: claude + ntn; codex is installed by setup-cli.sh)
if command -v claude &>/dev/null; then
  claude update &>/dev/null || true
else
  curl -fsSL https://claude.ai/install.sh | bash &>/dev/null || true
fi
if command -v ntn &>/dev/null; then
  ntn update &>/dev/null || true
else
  curl -fsSL https://ntn.dev | bash &>/dev/null || true
fi

## Agent plugins; model and runtime preferences remain user-managed.
if command -v claude &>/dev/null; then
  claude plugin install ponytail --marketplace DietrichGebert/ponytail \
    || echo "Claude: Ponytail install failed" >&2
  claude plugin install terse --marketplace lowenbjer/claude-terse \
    || echo "Claude: Terse install failed" >&2
fi
./setup-codex.sh plugins || echo "Codex: plugin setup failed" >&2

## REMINDER
echo ""
echo "┌──────────────────────────────┐"
echo "│                              │"
if [[ "$OSTYPE" == "darwin"* ]]; then
  echo "│  Remember to $(tput bold)source .zshrc$(tput sgr0)   │"
else
  echo "│  Remember to $(tput bold)source .bashrc$(tput sgr0)  │"
fi
if [[ -n "${RDP_PASSWORD:-}" ]]; then
  echo "│                              │"
  printf "│  RDP password: $(tput bold)%-13s$(tput sgr0)│\n" "$RDP_PASSWORD"
fi
echo "│                              │"
echo "└──────────────────────────────┘"
