#!/bin/bash
# Load a built plugin into a real OBS.app's libobs and check its source registers.
#
#   bash scripts/macos-load-test.sh <obs-gamestream-receiver.plugin> <OBS.app> <work directory>
#
# Copies OBS.app into the work directory once (refreshed when OBS's version
# changes), puts a tiny test program inside the copy so the plugin finds OBS's
# Qt and libobs the same way it does inside OBS, then loads the plugin.
# Works with only the Command Line Tools. Writes only inside the work directory.
set -euo pipefail

plugin="$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")"
obs_app="$2"
work="$3"
root="$(cd "$(dirname "$0")/.." && pwd -P)"

[ -d "$plugin/Contents/MacOS" ] || { echo "Plugin bundle not found: $plugin"; exit 1; }
[ -d "$obs_app/Contents/Frameworks/libobs.framework" ] || { echo "OBS.app with libobs not found: $obs_app"; exit 1; }

mkdir -p "$work"
copy="$work/OBS.app"
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$obs_app/Contents/Info.plist")"
if [ ! -d "$copy" ] || [ "$(cat "$work/obs-version" 2>/dev/null)" != "$version" ]; then
  echo "Copying OBS $version for the load test..."
  rm -rf "$copy"
  ditto "$obs_app" "$copy"
  echo "$version" > "$work/obs-version"
fi

test_binary="$copy/Contents/MacOS/gamestream-plugin-load-test"
clang -std=c11 -Wall -O0 -o "$test_binary" "$root/tests/macos_load_test.c"

config="$work/obs-config"
rm -rf "$config"
mkdir -p "$config"
echo "Loading $(basename "$plugin") into OBS $version ($(lipo -archs "$copy/Contents/Frameworks/libobs.framework/Versions/A/libobs"))"
"$test_binary" "$plugin" "$config"
