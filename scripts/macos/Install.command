#!/bin/bash
# Double-click to install GameStream Receiver into OBS.
# Copies obs-gamestream-receiver.plugin (next to this file) into your OBS
# plugins folder, backing up any older copy first.
cd "$(dirname "$0")" || exit 1

plugin_name="obs-gamestream-receiver.plugin"
obs_support="$HOME/Library/Application Support/obs-studio"
install_dir="$obs_support/plugins"
backup_dir="$obs_support/plugin-backups"

finish() {
  echo
  read -r -p "Press Return to close this window. " _
  exit "$1"
}

echo "GameStream Receiver for OBS - installer"
echo

if [[ ! -d "$plugin_name" ]]; then
  echo "Could not find $plugin_name next to this installer."
  echo "Unzip the whole download, then double-click Install.command inside that folder."
  finish 1
fi

if pgrep -x OBS >/dev/null; then
  echo "OBS is open and must be closed to install."
  read -r -p "Quit OBS now? Save your work in OBS first. [y/N] " reply
  if [[ "$reply" =~ ^[Yy]$ ]]; then
    osascript -e 'quit app "OBS"' >/dev/null 2>&1
    for _ in $(seq 1 30); do pgrep -x OBS >/dev/null || break; sleep 1; done
  fi
  if pgrep -x OBS >/dev/null; then
    echo "OBS is still open. Quit OBS, then double-click Install.command again."
    finish 1
  fi
fi

mkdir -p "$install_dir" || { echo "Could not create $install_dir"; finish 1; }
if [[ -d "$install_dir/$plugin_name" ]]; then
  mkdir -p "$backup_dir"
  backup="$backup_dir/obs-gamestream-receiver-$(date +%Y%m%d-%H%M%S).plugin"
  mv "$install_dir/$plugin_name" "$backup" || { echo "Could not move the old plugin aside."; finish 1; }
  echo "Old version backed up to: $backup"
fi

if ! ditto "$plugin_name" "$install_dir/$plugin_name"; then
  echo "Copying the plugin failed."
  finish 1
fi
# Downloaded files are quarantined by macOS; clear that so OBS can load the plugin.
xattr -dr com.apple.quarantine "$install_dir/$plugin_name" 2>/dev/null

if ! codesign --verify --deep --strict "$install_dir/$plugin_name" 2>/dev/null; then
  echo "Installed, but the plugin's signature check failed. Download it again and retry."
  finish 1
fi

echo "Installed to: $install_dir/$plugin_name"
echo
echo "Open OBS and add the source: + > GameStream Receiver (Moonlight 6.2)."
echo "The first time it connects, macOS asks whether OBS may use the local network: choose Allow."
finish 0
