#!/usr/bin/env bash
# Build and install GameStream Receiver for OBS on this Mac.
#
#   bash scripts/build-mac.sh
#
# Follows the same steps as the GitHub Mac build (Xcode preset, OBS's own
# FFmpeg from obs-deps, the bundled OpenSSL script, bundle-runtimes.py), then
# installs the signed plugin into your OBS plugins folder. Everything it prints
# is also saved to build-mac.log so you can send it if something fails.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
log="$root/build-mac.log"
: >"$log"
exec > >(tee -a "$log") 2>&1

plugin_name="obs-gamestream-receiver.plugin"
obs_support="$HOME/Library/Application Support/obs-studio"
install_dir="$obs_support/plugins"
backup_dir="$obs_support/plugin-backups"
obs_app="/Applications/OBS.app"
minimum_cmake="3.28"
minimum_obs="31.0"

step() { printf '\n==> %s\n' "$*"; }
ok() { printf '    OK: %s\n' "$*"; }
fail() {
  printf '\nSTOPPED: %s\n' "$*" >&2
  printf 'Full log: %s\n' "$log" >&2
  exit 1
}
ask() {
  local reply
  read -r -p "    $1 [y/N] " reply </dev/tty || return 1
  [[ "$reply" =~ ^[Yy]$ ]]
}
# version_at_least ACTUAL MINIMUM
version_at_least() {
  python3 - "$1" "$2" <<'EOF'
import re, sys
def parts(v): return [int(x) for x in re.findall(r"\d+", v)[:3]] + [0, 0, 0]
sys.exit(0 if parts(sys.argv[1])[:3] >= parts(sys.argv[2])[:3] else 1)
EOF
}

# ---------------------------------------------------------------------------
step "Checking this Mac"
[[ "$(uname -s)" == "Darwin" ]] || fail "This script only runs on macOS."
ok "macOS $(sw_vers -productVersion) on $(uname -m)"

# Full Xcode is required: the project's Mac preset uses the Xcode generator.
if ! xcodebuild -version >/dev/null 2>&1; then
  fail "Full Xcode is required (Command Line Tools alone are not enough).
  1. Install Xcode from the App Store.
  2. Open it once and accept the license.
  3. Run: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
  Then run this script again."
fi
ok "$(xcodebuild -version | head -1)"

command -v python3 >/dev/null || fail "python3 is missing. It comes with Xcode; run: xcode-select --install"
ok "python3 $(python3 -c 'import platform;print(platform.python_version())')"
command -v git >/dev/null || fail "git is missing. It comes with Xcode; run: xcode-select --install"
ok "git"
command -v perl >/dev/null && command -v make >/dev/null || fail "perl/make are missing (needed for OpenSSL). Run: xcode-select --install"
ok "perl and make"

if ! command -v cmake >/dev/null || ! version_at_least "$(cmake --version | head -1)" "$minimum_cmake"; then
  echo "    CMake $minimum_cmake or newer is needed."
  if command -v brew >/dev/null && ask "Install or update CMake with Homebrew now?"; then
    brew install cmake || brew upgrade cmake || true
  fi
  command -v cmake >/dev/null && version_at_least "$(cmake --version | head -1)" "$minimum_cmake" \
    || fail "CMake $minimum_cmake+ is required. Install it with 'brew install cmake' or from https://cmake.org/download/"
fi
ok "$(cmake --version | head -1)"

[[ -d "$obs_app" ]] || fail "OBS was not found at $obs_app. Install OBS $minimum_obs or newer first."
obs_version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$obs_app/Contents/Info.plist" 2>/dev/null || echo 0)"
version_at_least "$obs_version" "$minimum_obs" || fail "OBS $obs_version is installed; $minimum_obs or newer is required."
ok "OBS $obs_version"

echo "    The first build downloads the OBS SDK, OBS's FFmpeg build and OpenSSL (needs internet; takes a while)."

# ---------------------------------------------------------------------------
step "Building OpenSSL (skipped if already built)"
bash scripts/build-crypto-macos.sh || fail "OpenSSL build failed."
ok "OpenSSL ready"

step "Configuring the plugin"
cmake --preset macos \
  -DOPENSSL_ROOT_DIR="$root/.deps/openssl-universal" \
  -DOPENSSL_USE_STATIC_LIBS=ON \
  -DRECEIVER_BUILD_TESTS=OFF \
  -DCMAKE_COMPILE_WARNING_AS_ERROR=OFF \
  || fail "CMake configure failed. Look for the first 'CMake Error' above."
ok "configured"

step "Compiling (Apple Silicon + Intel, same as the GitHub build)"
cmake --build --preset macos --parallel "$(sysctl -n hw.ncpu)" \
  || fail "Compile failed. Search the log for ': error:' to find the first error."
original="$(find build_macos -maxdepth 3 -name "$plugin_name" -type d | head -1)"
[[ -n "$original" ]] || fail "The build finished but $plugin_name was not found in build_macos."
ok "built $original"

step "Bundling libraries and signing"
stage="$root/package/macos"
rm -rf "$stage"
mkdir -p "$stage"
ditto "$original" "$stage/$plugin_name"
python3 scripts/bundle-runtimes.py "$stage/$plugin_name" .deps || fail "Bundling or signing failed."
codesign --verify --deep --strict "$stage/$plugin_name" || fail "Signature check failed."
ok "bundled and signed"

# ---------------------------------------------------------------------------
step "Installing into OBS"
if pgrep -x OBS >/dev/null; then
  echo "    OBS is running and must be closed to install."
  if ask "Quit OBS now? (save your work in OBS first)"; then
    osascript -e 'quit app "OBS"' >/dev/null 2>&1 || true
    for _ in $(seq 1 30); do pgrep -x OBS >/dev/null || break; sleep 1; done
  fi
  pgrep -x OBS >/dev/null && fail "OBS is still running. Quit OBS, then run this script again (it will reuse the build)."
fi
ok "OBS is closed"

mkdir -p "$install_dir"
if [[ -d "$install_dir/$plugin_name" ]]; then
  mkdir -p "$backup_dir"
  backup="$backup_dir/obs-gamestream-receiver-$(date +%Y%m%d-%H%M%S).plugin"
  mv "$install_dir/$plugin_name" "$backup"
  ok "old plugin backed up to $backup"
fi
ditto "$stage/$plugin_name" "$install_dir/$plugin_name"

installed="$install_dir/$plugin_name"
[[ -x "$installed/Contents/MacOS/obs-gamestream-receiver" ]] || fail "Install check failed: plugin executable missing."
codesign --verify --deep --strict "$installed" || fail "Install check failed: signature invalid after copying."
ok "installed to $installed"

step "Done"
cat <<EOF
    1. Open OBS.
    2. Add a source: + > GameStream Receiver (Moonlight 6.2).
    3. If the source is missing: Help > Log Files > View Current Log, and search for "GameStream".
    The first time it connects, macOS asks whether OBS may use the local network: choose Allow.
    Build log: $log
EOF
