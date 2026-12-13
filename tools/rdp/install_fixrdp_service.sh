#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Install scripts to ~/.local/bin
mkdir -p ~/.local/bin
cp "$SCRIPT_DIR/fix-rdp.py" ~/.local/bin/
cp "$SCRIPT_DIR/monitor-rdp.sh" ~/.local/bin/
chmod +x ~/.local/bin/fix-rdp.py ~/.local/bin/monitor-rdp.sh

# fix-rdp.py runs through uv. On a first provision this runs before setup-cli.sh, so install
# uv here when it is missing, then fetch the script's dependency while the network is up.
export PATH="$HOME/.local/bin:$PATH"
command -v uv >/dev/null 2>&1 || curl -LsSf https://astral.sh/uv/install.sh | sh -s -- --quiet
uv sync --quiet --script ~/.local/bin/fix-rdp.py ||
  echo "fix-rdp: dependency fetch failed, the first RDP connection will fetch it" >&2

# Install systemd user service
mkdir -p ~/.config/systemd/user
cp "$SCRIPT_DIR/rdp-display-fix.service" ~/.config/systemd/user/

# Enable and restart service
systemctl --user daemon-reload
systemctl --user enable rdp-display-fix.service
systemctl --user restart rdp-display-fix.service
