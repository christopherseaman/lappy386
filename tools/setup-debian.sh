#!/bin/bash

# Detect architecture
ARCH=$(uname -m)
case "$ARCH" in
x86_64)
  NVIM_ARCH="linux-x86_64"
  CODE_ARCH="linux-deb-x64"
  OBSIDIAN_ARCH="amd64"
  FASTFETCH_ARCH="amd64"
  ;;
aarch64 | arm64)
  NVIM_ARCH="linux-arm64"
  CODE_ARCH="linux-deb-arm64"
  OBSIDIAN_ARCH="arm64"
  FASTFETCH_ARCH="aarch64"
  ;;
*)
  echo "Unsupported architecture: $ARCH"
  exit 1
  ;;
esac

echo "Detected architecture: $ARCH"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

## Host detection. /etc/hypercube marks CLI-only hosts: no GUI apps, ssh server, VM tools,
## ChromeOS packages or RDP. Elsewhere, GUI apps and fonts install only on hosts that
## boot to graphical.target.
HYPERCUBE=0
[ -f /etc/hypercube ] && HYPERCUBE=1
GUI=0
if [ "$HYPERCUBE" != 1 ] && [ "$(systemctl get-default 2>/dev/null)" = "graphical.target" ]; then
  GUI=1
fi

## GPU ACCESS
getent group render >/dev/null || sudo groupadd render
sudo usermod -aG render "$(whoami)"

## LOGIN SHELL: ensure bash (cloud-init/installer sometimes leaves /bin/sh)
BASH_PATH="$(command -v bash)"
if [ "$(getent passwd "$USER" | cut -d: -f7)" != "$BASH_PATH" ]; then
  echo "Setting login shell to $BASH_PATH for $USER..."
  sudo chsh -s "$BASH_PATH" "$USER"
fi

## Remove snapd if present
if command -v snap &>/dev/null; then
  echo "Removing snapd and all installed snaps..."
  # Remove all non-base snaps first, then bases, then snapd
  snap list 2>/dev/null | awk 'NR>1 && $1!="snapd" && $NF!~/base/ {print $1}' | while read -r pkg; do
    sudo snap remove --purge "$pkg" 2>/dev/null
  done
  snap list 2>/dev/null | awk 'NR>1 && $1!="snapd" && $NF~/base/ {print $1}' | while read -r pkg; do
    sudo snap remove --purge "$pkg" 2>/dev/null
  done
  sudo snap remove --purge snapd 2>/dev/null
  sudo apt purge --quiet -qq -y --allow-change-held-packages snapd gnome-software-plugin-snap
  sudo apt-mark hold snapd
  rm -rf ~/snap
fi

## Package Update and Install
sudo apt update --quiet -qq
#sudo apt full-upgrade --quiet -qq -y --allow-change-held-packages
# CLI packages from artifacts/apt-cli.lst plus gh (its apt repo is configured here),
# wget (used for release downloads) and rsync (required by Zed for self-updates).
# Non-hypercube hosts also get the ssh server. GUI hosts also get desktop fonts and
# x11-utils (used by the ChromeOS Zed launcher).
mapfile -t APT_PACKAGES < <(grep -vE '^[[:space:]]*#|^[[:space:]]*$' "$SCRIPT_DIR/artifacts/apt-cli.lst")
APT_PACKAGES+=(gh wget rsync)
[ "$HYPERCUBE" = 1 ] || APT_PACKAGES+=(openssh-server)
if [ "$GUI" = 1 ]; then
  APT_PACKAGES+=(fontconfig fonts-symbola x11-utils)
fi
sudo apt install --quiet -qq -y --allow-change-held-packages "${APT_PACKAGES[@]}"
sudo apt autoremove --quiet -qq -y

## VM tools (clipboard/resize, host integration)
if [ "$HYPERCUBE" != 1 ] && systemd-detect-virt --quiet 2>/dev/null; then
  echo "VM detected, installing guest tools..."
  VM_PACKAGES=(qemu-guest-agent)
  [ "$GUI" = 1 ] && VM_PACKAGES+=(spice-vdagent)
  sudo apt install --quiet -qq -y --allow-change-held-packages "${VM_PACKAGES[@]}"
fi

## Install VS Code if not present
if [ "$GUI" = 1 ] && ! command -v code &>/dev/null; then
  echo "Installing VS Code..."
  if [[ -n "${CODE_ARCH:-}" ]]; then
    wget -q -O /tmp/vscode.deb "https://code.visualstudio.com/sha/download?build=stable&os=${CODE_ARCH}"
    sudo apt install --quiet -qq -y --allow-change-held-packages /tmp/vscode.deb
    rm /tmp/vscode.deb
  else
    echo "  Skipping VS Code: unknown architecture $ARCH"
  fi
fi

## Install Zed editor if not present
if [ "$GUI" = 1 ] && ! command -v zed &>/dev/null; then
  echo "Installing Zed editor..."
  curl -f https://zed.dev/install.sh | sh
fi

## ChromeOS: Zed only honours GPUI_X11_SCALE_FACTOR on X11, so launch it through XWayland
## at a fixed scale. Use server-side decorations so ChromeOS/Sommelier can provide the
## window frame and apply its light/dark appearance. Runs outside the install guard and is
## idempotent, so a re-run repairs the launcher entry if the installer or an update
## regenerated it.
if [ "$GUI" = 1 ] && [ -f /dev/.container_token ]; then
  ZED_DESKTOP="$HOME/.local/share/applications/dev.zed.Zed.desktop"
  ZED_CHROMEOS_LAUNCHER="$HOME/.local/bin/zed-chromeos"
  mkdir -p "$(dirname "$ZED_CHROMEOS_LAUNCHER")"
  install -m 0755 "$SCRIPT_DIR/artifacts/zed-chromeos" "$ZED_CHROMEOS_LAUNCHER"
  if [ -f "$ZED_DESKTOP" ]; then
    sed -i -E \
      -e "s|^Exec=env -u WAYLAND_DISPLAY XDG_SESSION_TYPE=x11 GPUI_X11_SCALE_FACTOR=2( ZED_WINDOW_DECORATIONS=server)? [^ ]+|Exec=$ZED_CHROMEOS_LAUNCHER|" \
      -e "s|^Exec=[^ ]+|Exec=$ZED_CHROMEOS_LAUNCHER|" \
      "$ZED_DESKTOP"
  fi
fi

## Install Ghostty if not present (Debian trixie / Ubuntu via mkasberg/ghostty-ubuntu)
if [ "$GUI" = 1 ] && ! command -v ghostty &>/dev/null; then
  echo "Installing Ghostty..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/mkasberg/ghostty-ubuntu/HEAD/install.sh)"

  ## ChromeOS: drop the lappy386 ghost as the launcher icon while Chrome's
  ## icon cache is still cold (Chrome only re-fetches on app install/uninstall).
  if [ -f /dev/.container_token ]; then
    ICON_SRC="$SCRIPT_DIR/../theme/icons/hicolor/256x256/apps/com.mitchellh.ghostty.png"
    ICON_DST="$HOME/.local/share/icons/hicolor/256x256/apps/com.mitchellh.ghostty.png"
    if [ -f "$ICON_SRC" ]; then
      mkdir -p "$(dirname "$ICON_DST")"
      cp "$ICON_SRC" "$ICON_DST"
    fi
  fi
fi

## Seed ghostty config on fresh installs only (preserves per-machine tweaks on re-runs)
GHOSTTY_CONFIG="$HOME/.config/ghostty/config.ghostty"
if [ "$GUI" = 1 ] && [ ! -f "$GHOSTTY_CONFIG" ]; then
  echo "Seeding ghostty config from repo..."
  mkdir -p "$(dirname "$GHOSTTY_CONFIG")"
  cp "$SCRIPT_DIR/../theme/config.ghostty" "$GHOSTTY_CONFIG"
fi

# ## Install or update Obsidian
# OBSIDIAN_LATEST=$(curl -s https://api.github.com/repos/obsidianmd/obsidian-releases/releases/latest | grep '"tag_name":' | sed -E 's/.*"v([^"]+)".*/\1/')
# if [ "$OBSIDIAN_ARCH" = "amd64" ]; then
#   OBSIDIAN_CURRENT=$(dpkg-query -W -f='${Version}' obsidian 2>/dev/null || true)
# else
#   OBSIDIAN_CURRENT=$(cat "$HOME/.local/share/obsidian/.version" 2>/dev/null || true)
# fi
# if [ "$OBSIDIAN_ARCH" = "amd64" ]; then
#   if [ "$OBSIDIAN_CURRENT" != "$OBSIDIAN_LATEST" ]; then
#     echo "Installing Obsidian: ${OBSIDIAN_CURRENT:-none} -> $OBSIDIAN_LATEST"
#     wget -q "https://github.com/obsidianmd/obsidian-releases/releases/download/v${OBSIDIAN_LATEST}/obsidian_${OBSIDIAN_LATEST}_${OBSIDIAN_ARCH}.deb" -O /tmp/obsidian.deb
#     sudo apt install --quiet -qq -y --allow-change-held-packages /tmp/obsidian.deb
#     rm /tmp/obsidian.deb
#   else
#     echo "Obsidian already at latest ($OBSIDIAN_LATEST), skipping."
#   fi
# else
#   if [ "$OBSIDIAN_CURRENT" != "$OBSIDIAN_LATEST" ]; then
#     echo "Installing Obsidian: ${OBSIDIAN_CURRENT:-none} -> $OBSIDIAN_LATEST"
#     wget -q "https://github.com/obsidianmd/obsidian-releases/releases/download/v${OBSIDIAN_LATEST}/obsidian-${OBSIDIAN_LATEST}-${OBSIDIAN_ARCH}.tar.gz" -O /tmp/obsidian.tar.gz
#     rm -rf "$HOME/.local/share/obsidian"
#     mkdir -p "$HOME/.local/share/obsidian"
#     tar -xzf /tmp/obsidian.tar.gz -C "$HOME/.local/share/obsidian" --strip-components=1
#     rm /tmp/obsidian.tar.gz
#     echo "$OBSIDIAN_LATEST" >"$HOME/.local/share/obsidian/.version"
#   else
#     echo "Obsidian already at latest ($OBSIDIAN_LATEST), skipping."
#   fi
#   sudo chown root:root "$HOME/.local/share/obsidian/chrome-sandbox"
#   sudo chmod 4755 "$HOME/.local/share/obsidian/chrome-sandbox"
#   ln -sf "$HOME/.local/share/obsidian/obsidian" "$HOME/.local/bin/obsidian"
#   mkdir -p "$HOME/.local/share/applications"
#   cat >"$HOME/.local/share/applications/obsidian.desktop" <<DESKTOP
# [Desktop Entry]
# Name=Obsidian
# Exec=$HOME/.local/share/obsidian/obsidian %u
# Icon=$HOME/.local/share/obsidian/resources/icon.png
# Type=Application
# Categories=Office;
# MimeType=x-scheme-handler/obsidian;
# DESKTOP
# fi

## Firefox from Mozilla apt repo (GUI hosts only; skip on RPi and ChromeOS)
if [ "$GUI" = 1 ]; then
  if [ -f /etc/rpi-issue ]; then
    echo "Firefox: skipped (Raspberry Pi)"
  elif [ -f /dev/.container_token ]; then
    echo "Firefox: skipped (ChromeOS)"
  else
    "$SCRIPT_DIR/setup-firefox.sh"
  fi
fi

# Install or update Neovim from GitHub releases (always ensure latest)
NVIM_LATEST=$(curl -s https://api.github.com/repos/neovim/neovim/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
NVIM_CURRENT=$(nvim --version 2>/dev/null | head -1 | sed -E 's/NVIM //' || true)
if [ "$NVIM_CURRENT" != "$NVIM_LATEST" ]; then
  echo "Updating Neovim: ${NVIM_CURRENT:-none} -> $NVIM_LATEST"
  wget -q "https://github.com/neovim/neovim/releases/download/${NVIM_LATEST}/nvim-${NVIM_ARCH}.tar.gz" -O /tmp/nvim.tar.gz
  sudo rm -rf /opt/nvim-${NVIM_ARCH}
  sudo tar -xzf /tmp/nvim.tar.gz -C /opt
  sudo ln -sf /opt/nvim-${NVIM_ARCH}/bin/nvim /usr/local/bin/nvim
  rm /tmp/nvim.tar.gz
else
  echo "Neovim already at latest ($NVIM_LATEST), skipping."
fi

## Install or update fastfetch from GitHub releases (apt version lags upstream)
FASTFETCH_LATEST=$(curl -s https://api.github.com/repos/fastfetch-cli/fastfetch/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
FASTFETCH_CURRENT=$(fastfetch --version 2>/dev/null | awk '{print $2}' || true)
if [ "$FASTFETCH_CURRENT" != "$FASTFETCH_LATEST" ]; then
  echo "Updating fastfetch: ${FASTFETCH_CURRENT:-none} -> $FASTFETCH_LATEST"
  wget -q "https://github.com/fastfetch-cli/fastfetch/releases/download/${FASTFETCH_LATEST}/fastfetch-linux-${FASTFETCH_ARCH}.deb" -O /tmp/fastfetch.deb
  sudo apt install --quiet -qq -y --allow-change-held-packages /tmp/fastfetch.deb
  rm /tmp/fastfetch.deb
else
  echo "fastfetch already at latest ($FASTFETCH_LATEST), skipping."
fi

## INSTALL NERD FONTS (skip if already present)
FONT_DIR="$HOME/.local/share/fonts"
FONTS_NEEDED=()
for font in FiraCode FiraMono 0xProto; do
  if [ ! -d "$FONT_DIR/$font" ] || [ -z "$(ls -A "$FONT_DIR/$font" 2>/dev/null)" ]; then
    FONTS_NEEDED+=("$font")
  fi
done
if [ "$GUI" != 1 ]; then
  : # CLI-only host
elif [ ${#FONTS_NEEDED[@]} -gt 0 ]; then
  echo "Installing Nerd Fonts: ${FONTS_NEEDED[*]}..."
  NERD_FONTS_VERSION=$(curl -s https://api.github.com/repos/ryanoasis/nerd-fonts/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
  mkdir -p "$FONT_DIR"
  for font in "${FONTS_NEEDED[@]}"; do
    echo "  Installing $font Nerd Font..."
    wget -q "https://github.com/ryanoasis/nerd-fonts/releases/download/${NERD_FONTS_VERSION}/${font}.tar.xz" -O /tmp/${font}.tar.xz
    mkdir -p "$FONT_DIR/$font"
    tar -xf /tmp/${font}.tar.xz -C "$FONT_DIR/$font"
    rm /tmp/${font}.tar.xz
  done
  fc-cache -f "$FONT_DIR"
else
  echo "Nerd Fonts already installed, skipping."
fi

## Debian Trixie: enable backports and install crostini packages
if grep -q 'VERSION_CODENAME=trixie' /etc/os-release 2>/dev/null; then
  echo "Trixie detected, enabling backports..."
  sudo cp "$SCRIPT_DIR/artifacts/debian-backports.sources" /etc/apt/sources.list.d/
  sudo cp "$SCRIPT_DIR/artifacts/99-prefer-backports" /etc/apt/preferences.d/
  sudo apt update --quiet -qq
  # Hypercube images are built fresh, so they take backports now. full-upgrade removes a package
  # whose arm64 backport is missing while its arch-all half moved up (git, git-man), so reinstall
  # the list and let apt step that half back down.
  if [ "$HYPERCUBE" = 1 ]; then
    sudo apt full-upgrade --quiet -qq -y --allow-change-held-packages
    sudo apt install --quiet -qq -y --allow-change-held-packages --allow-downgrades "${APT_PACKAGES[@]}"
  fi

  if [ "$HYPERCUBE" != 1 ] && [ -f /dev/.container_token ]; then
    echo "ChromeOS detected, installing ChromeOS packages..."
    sudo apt install --quiet -qq -y --allow-change-held-packages \
      cros-apt-config \
      cros-logging \
      cros-pipe-config \
      cros-sudo-config \
      cros-adapta \
      cros-host-fonts \
      cros-notificationd \
      cros-systemd-overrides \
      cros-ui-config \
      cros-xdg-desktop-portal \
      dbus-x11 \
      file \
      iptables \
      unzip
  fi
fi

## Headless RDP setup (if GDM is installed, never on hypercube hosts)
if [ "$HYPERCUBE" != 1 ] && dpkg -l gdm3 &>/dev/null; then
  echo "GDM detected, setting up headless RDP..."
  sudo --preserve-env=RDP_PASSWORD "$SCRIPT_DIR/rdp/setup-headless-rdp.sh" --auto

  FIXRDP_OUTPUT=$(DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus" \
  XDG_RUNTIME_DIR="/run/user/$(id -u)" \
    bash "$SCRIPT_DIR/rdp/install_fixrdp_service.sh" 2>&1) &&
    echo "RDP display fix service installed." ||
    {
      echo "Warning: RDP display fix service install failed:" >&2
      echo "$FIXRDP_OUTPUT" >&2
    }
fi

echo "Debian installation complete."

## RUN COMMON SETUP
./setup-common.sh
