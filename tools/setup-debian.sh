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
if [ "$HYPERCUBE" = 1 ]; then
  echo "hypercube detected, CLI-only setup..."
elif [ "$GUI" = 1 ]; then
  echo "Graphical target detected, including GUI apps..."
fi

## GPU ACCESS
getent group render >/dev/null || sudo groupadd render
sudo usermod -aG render "$(whoami)"

## Remove snapd if present
if command -v snap &>/dev/null; then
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
sudo apt full-upgrade --quiet -qq -y --allow-change-held-packages
# CLI packages from artifacts/apt-cli.lst plus gh (its apt repo is configured here)
# and wget (used for release downloads). Non-hypercube hosts also get the ssh server,
# rsync (Zed self-updates, hosts/carnac/migrate-home.sh) and unar (the extract function;
# it pulls in GNUstep and ICU). GUI hosts also get desktop fonts and x11-utils (used by
# the ChromeOS Zed launcher).
mapfile -t APT_PACKAGES < <(grep -vE '^[[:space:]]*#|^[[:space:]]*$' "$SCRIPT_DIR/artifacts/apt-cli.lst")
APT_PACKAGES+=(gh wget)
[ "$HYPERCUBE" = 1 ] || APT_PACKAGES+=(openssh-server rsync unar)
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

# Install or update Neovim from the latest GitHub release tarball. The installed Neovim is
# replaced only after a readable tarball has arrived. An unreachable GitHub or a failed
# download keeps it quietly; a release without a tarball for this host is an error.
install_neovim() {
  local rc=0
  NVIM_LATEST=$(curl -s https://api.github.com/repos/neovim/neovim/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
  NVIM_CURRENT=$(nvim --version 2>/dev/null | head -1 | sed -E 's/NVIM //' || true)
  NVIM_URL="https://github.com/neovim/neovim/releases/download/${NVIM_LATEST}/nvim-${NVIM_ARCH}.tar.gz"
  if [ -z "$NVIM_LATEST" ]; then
    echo "Neovim: GitHub release lookup failed, keeping ${NVIM_CURRENT:-no} installed version." >&2
    rc=1
  elif [ "$NVIM_CURRENT" != "$NVIM_LATEST" ]; then
    wget -q "$NVIM_URL" -O /tmp/nvim.tar.gz
    case $? in
    0)
      if tar -tzf /tmp/nvim.tar.gz >/dev/null 2>&1; then
        sudo rm -rf /opt/nvim-${NVIM_ARCH}
        sudo tar -xzf /tmp/nvim.tar.gz -C /opt
        sudo ln -sf /opt/nvim-${NVIM_ARCH}/bin/nvim /usr/local/bin/nvim
      else
        echo "Neovim: $NVIM_LATEST download is not a readable archive, keeping ${NVIM_CURRENT:-no} installed version." >&2
        rc=1
      fi
      ;;
    8) # wget: the server answered with an HTTP error, for a release asset usually 404
      echo "ERROR: Neovim $NVIM_LATEST not installed, GitHub refused $NVIM_URL (no tarball for this host?)" >&2
      rc=1
      ;;
    *)
      echo "Neovim: download of $NVIM_LATEST failed, keeping ${NVIM_CURRENT:-no} installed version." >&2
      rc=1
      ;;
    esac
  fi
  rm -f /tmp/nvim.tar.gz
  return "$rc"
}
. "$SCRIPT_DIR/step.sh"
step "Neovim" install_neovim

## Install or update fastfetch from GitHub releases (apt version lags upstream).
## hypercube hosts skip it; their shells skip the greeting too.
install_fastfetch() {
  FASTFETCH_LATEST=$(curl -s https://api.github.com/repos/fastfetch-cli/fastfetch/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
  FASTFETCH_CURRENT=$(fastfetch --version 2>/dev/null | awk '{print $2}' || true)
  if [ -n "$FASTFETCH_LATEST" ] && [ "$FASTFETCH_CURRENT" != "$FASTFETCH_LATEST" ]; then
    wget -q "https://github.com/fastfetch-cli/fastfetch/releases/download/${FASTFETCH_LATEST}/fastfetch-linux-${FASTFETCH_ARCH}.deb" -O /tmp/fastfetch.deb
    sudo apt install --quiet -qq -y --allow-change-held-packages /tmp/fastfetch.deb || return 1
    rm /tmp/fastfetch.deb
  fi
}
[ "$HYPERCUBE" = 1 ] || step "fastfetch" install_fastfetch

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
  install_fonts() {
    NERD_FONTS_VERSION=$(curl -s https://api.github.com/repos/ryanoasis/nerd-fonts/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
    mkdir -p "$FONT_DIR"
    for font in "${FONTS_NEEDED[@]}"; do
      wget -q "https://github.com/ryanoasis/nerd-fonts/releases/download/${NERD_FONTS_VERSION}/${font}.tar.xz" -O /tmp/${font}.tar.xz
      mkdir -p "$FONT_DIR/$font"
      tar -xf /tmp/${font}.tar.xz -C "$FONT_DIR/$font"
      rm /tmp/${font}.tar.xz
    done
    fc-cache -f "$FONT_DIR"
  }
  step "Nerd Fonts" install_fonts
fi

## Debian Trixie: enable backports and install crostini packages
if grep -q 'VERSION_CODENAME=trixie' /etc/os-release 2>/dev/null; then
  # hypercube images ship backports with their own priority. Any other host that already
  # lists trixie-backports (enabled or deliberately disabled) keeps its own source file.
  # No pin priority is set here: apt's default for backports applies.
  if [ "$HYPERCUBE" != 1 ] && ! grep -rqsE '^[^#]*trixie-backports' /etc/apt/sources.list /etc/apt/sources.list.d/; then
    echo "Trixie detected, enabling backports..."
    sudo cp "$SCRIPT_DIR/artifacts/debian-backports.sources" /etc/apt/sources.list.d/
    sudo apt update --quiet -qq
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

  if ! FIXRDP_OUTPUT=$(DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus" \
    XDG_RUNTIME_DIR="/run/user/$(id -u)" \
    bash "$SCRIPT_DIR/rdp/install_fixrdp_service.sh" 2>&1); then
    echo "Warning: RDP display fix service install failed:" >&2
    echo "$FIXRDP_OUTPUT" >&2
  fi
fi


## RUN COMMON SETUP
./setup-common.sh
