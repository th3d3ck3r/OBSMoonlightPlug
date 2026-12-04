#!/bin/bash
# Load a built plugin into a real OBS.app's libobs and check its source registers.
#
#   bash scripts/macos-load-test.sh <obs-gamestream-receiver.plugin> <OBS.app> <work directory>
#
# Builds a small stand-in app folder in the work directory:
#   host/Contents/MacOS/gamestream-plugin-load-test   (the test program)
#   host/Contents/Frameworks -> <OBS.app>/Contents/Frameworks   (a link, not a copy)
# so the plugin finds OBS's Qt and libobs through @executable_path/../Frameworks,
# exactly as it does inside OBS. OBS.app itself is never copied or modified
# (macOS protects app bundles from being changed). Works with only the Command
# Line Tools. Writes only inside the work directory.
set -euo pipefail

plugin="$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")"
obs_app="$(cd "$2" && pwd -P)"
work="$3"
root="$(cd "$(dirname "$0")/.." && pwd -P)"

[ -d "$plugin/Contents/MacOS" ] || { echo "Plugin bundle not found: $plugin"; exit 1; }
[ -d "$obs_app/Contents/Frameworks/libobs.framework" ] || { echo "OBS.app with libobs not found: $obs_app"; exit 1; }

mkdir -p "$work"
# Earlier versions copied OBS.app here; remove that copy if macOS allows it.
[ -d "$work/OBS.app" ] && { rm -rf "$work/OBS.app" 2>/dev/null || echo "Note: could not remove the old copy at $work/OBS.app; you can delete it by hand."; }

host="$work/host/Contents"
mkdir -p "$host/MacOS"
ln -sfn "$obs_app/Contents/Frameworks" "$host/Frameworks"

test_binary="$host/MacOS/gamestream-plugin-load-test"
clang -std=c11 -Wall -O0 -o "$test_binary" "$root/tests/macos_load_test.c"

config="$work/obs-config"
rm -rf "$config"
mkdir -p "$config"
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$obs_app/Contents/Info.plist" 2>/dev/null || echo '?')"
echo "Loading $(basename "$plugin") into OBS $version ($(lipo -archs "$obs_app/Contents/Frameworks/libobs.framework/Versions/A/libobs"))"
"$test_binary" "$plugin" "$config"
