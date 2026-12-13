# lappy386
Automated setup scripts for new laptops and development environments.

## Quick Start

Run the main setup script to automatically detect your OS and configure your development environment:

```bash
./setup.sh
```

This will:
- Install essential development tools and packages
- Configure dotfiles (bashrc, tmux, nvim, etc.)
- Set up Git configuration
- Install modern CLI tools (starship, fastfetch, helix, etc.)

After setup completes, remember to run `gh auth login` to authenticate with GitHub.

## Manual Setup

You can also run platform-specific scripts directly:

These read `artifacts/` by relative path, so run them from `tools/`:

- **Debian/Ubuntu**: `cd tools && ./setup-debian.sh`
- **macOS**: `cd tools && ./setup-macos.sh`
- **Common configuration**: `cd tools && ./setup-common.sh` (bash and zsh dotfiles, git, SSH, nvim, Ponytail and Terse for Claude + Codex)
- **Shared CLI layer**: `cd tools && ./setup-cli.sh` (starship, asdf with Node LTS, uv with a default Python, yt-dlp, deno, codex)
- **Agent extras for Claude and Codex**: `cd tools && ./agents.sh mcp [notion|atlassian|ucsf-confluence]` (MCP servers, interactive), `./agents.sh plugins` (Ponytail and Terse, also run by setup-common.sh)

Claude and Codex settings remain user-managed; setup does not merge agent settings.

Neovim config deployment preserves live-only files and `lazy-lock.json`. Changed
repo-managed files replace their live counterparts, keeping one previous version
per file in `${XDG_STATE_HOME:-$HOME/.local/state}/nvim-config-backup`. Identical reruns
leave files and backups untouched; files removed from the repo are not pruned live.
Avante defaults to the Claude provider with a Pro/Max subscription; sign in once with
`:Avante claude login`. ChatGPT subscription (`:Avante chatgpt login`) and Copilot are
configured too and selected by one line in `lua/plugins/ai.lua`. Setup installs Node LTS
through asdf on hosts without a `node`; hosts with `/etc/hypercube` skip it.

## Host-Specific Configurations

The `hosts/` directory contains configuration files and setup scripts for specific machines.

# Raspberry Pi 5

 - [`input-remapper`](https://github.com/sezanzeb/input-remapper): bluetooth remote config
 - DRM: widevine ARM64 only provided by Raspberry Pi OS at `/opt/WidevineCdm` 
 - `xrdp`: apt version okay, change `thinclient_drives` to `.thinclient_drives` in `/etc/xrdp/sesman.ini`
```
[Chansrv]
FuseMountName=.thinclient_drives
```


# MacMini6,2

## Auto reboot on power failure

https://www.mythic-beasts.com/support/servers/colo/macmini

/etc/rc.local
`setpci -s 0:1f.0 0xa4.b=0`

## Mute startup chime
https://wiki.archlinux.org/title/Mac#Mute_startup_chime
