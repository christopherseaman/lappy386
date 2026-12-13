#!/bin/bash

## COPY CONFIGS
mkdir -p ~/Library/Application\ Support/com.mitchellh.ghostty
cp artifacts/ghostty.config ~/Library/Application\ Support/com.mitchellh.ghostty/config
## HOMEBREW
if ! command -v brew &>/dev/null; then
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
else
  brew update --quiet >/dev/null
fi

## BREW PACKAGES
brew upgrade --quiet >/dev/null

brew install --quiet $(grep -v '#' artifacts/brew.lst) >/dev/null

brew install --cask --quiet $(grep -v '#' artifacts/fonts.lst) >/dev/null

installed_casks=$(brew list --cask -1)
new_casks=()
for cask in $(grep -v '#' artifacts/cask.lst); do
  if ! echo "$installed_casks" | grep -qx "$cask"; then
    new_casks+=("$cask")
  fi
done
if [[ ${#new_casks[@]} -gt 0 ]]; then
  for cask in "${new_casks[@]}"; do
    brew install --cask --quiet "$cask" >/dev/null
  done
fi

brew cleanup --quiet >/dev/null

## DOCK
if defaults read com.apple.dock persistent-apps | grep -q "Music.app"; then
  defaults write com.apple.dock persistent-apps -array
fi
defaults write com.apple.dock autohide -bool true
defaults write com.apple.dock magnification -bool true
defaults write com.apple.dock largesize -int 128
killall Dock

## Scripts for ~/.local/bin
mkdir -p ~/.local/bin
install -m 0755 artifacts/grpc ~/.local/bin/grpc

## RUN COMMON SETUP
./setup-common.sh
