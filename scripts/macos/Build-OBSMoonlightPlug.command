#!/bin/bash
# =============================================================================
#  One-click builder for OBSMoonlightPlug (GameStream Receiver for OBS)
#
#  Put this file in an empty folder (no spaces in the folder path) and
#  double-click it. Everything it downloads or builds stays in that folder:
#
#    source/   the project, cloned with git
#    tools/    private tools it downloads (CMake), never installed system-wide
#    logs/     full logs of each run (last 10 runs kept)
#    output/   the finished, signed obs-gamestream-receiver.plugin
#    cache/    notes that make re-runs faster
#
#  Needs only Apple's Command Line Tools (no Xcode): it builds against the
#  OBS installed in /Applications. If OBS is not installed but full Xcode is,
#  it builds the universal (Apple Silicon + Intel) plugin with Xcode instead.
#
#  Written for the bash 3.2 that ships with macOS.
# =============================================================================

# ----------------------------------------------------------------- settings --
REPO_URL="https://github.com/th3d3ck3r/OBSMoonlightPlug.git"
BRANCH=""   # empty: keep building the branch already in source/ (main on the first run)
PROJECT_TITLE="OBSMoonlightPlug"
PROJECT_SUBTITLE="GameStream Receiver for OBS"
PLUGIN_NAME="obs-gamestream-receiver.plugin"
MIN_MACOS="13.0"
MIN_DISK_GB=10
MIN_CMAKE="3.28"
CMAKE_VERSION="3.31.6"
CMAKE_SHA256="330b9514f5112e5ed4fb08b8b05803b776fd9b539a6ae12927d14dcc0ee2ba8d"
MIN_OBS="31.0"

# ------------------------------------------------------------------- set-up --
export LC_CTYPE="${LC_CTYPE:-en_US.UTF-8}"
HERE="$(cd "$(dirname "$0")" && pwd -P)"
SRC="$HERE/source"
TOOLS="$HERE/tools"
CACHE="$HERE/cache"
OUT="$HERE/output"
RUN_ID="$(date +%Y%m%d-%H%M%S)"
LOGS="$HERE/logs/$RUN_ID"
START_TIME=$(date +%s)
CURRENT_PID=""
RESULT="failed"
FAILED_AT=""
VERSION="?"
COMMIT="?"
TESTS_PASSED=0
TESTS_TOTAL=0
TESTS_FAILED_NAMES=""
BUILD_MODE=""        # clt (Command Line Tools + installed OBS) or xcode
HAVE_XCODE=0
OBS_VERSION=""
ARCH="$(uname -m)"
UPDATED=0

if [ -t 1 ]; then
  R=$'\033[31m'; G=$'\033[32m'; Y=$'\033[33m'; C=$'\033[36m'; D=$'\033[2m'; B=$'\033[1m'; N=$'\033[0m'
else
  R=""; G=""; Y=""; C=""; D=""; B=""; N=""
fi
SPIN=("⠋" "⠙" "⠹" "⠸" "⠼" "⠴" "⠦" "⠧" "⠇" "⠏")

# --------------------------------------------------------------- utilities --
# Width of the real terminal, read from the tty itself (works inside $(...)).
term_width() {
  local size cols
  size=$(stty size < /dev/tty 2>/dev/null)
  cols=${size#* }
  case "$cols" in ''|*[!0-9]*) cols=80 ;; esac
  W=$((cols - 2))
  [ "$W" -gt 78 ] && W=78
  [ "$W" -lt 40 ] && W=40
}

# Plain ASCII copy of a string, so widths are exact inside boxes.
asc() {
  printf '%s' "$1" | iconv -f UTF-8 -t ASCII//TRANSLIT 2>/dev/null || printf '%s' "$1" | LC_ALL=C tr -cd '\11\40-\176'
}

# Fit ASCII text into N columns, ending with "..." when cut.
fit() {
  local s="$1" n="$2"
  if [ "${#s}" -gt "$n" ]; then
    if [ "$n" -gt 3 ]; then s="${s:0:$((n - 3))}..."; else s="${s:0:$n}"; fi
  fi
  printf '%s' "$s"
}

# Fit a path, keeping its end (the useful part): ".../output/x.plugin"
fit_path() {
  local s="$1" n="$2"
  if [ "${#s}" -gt "$n" ]; then s="...${s:$((${#s} - n + 3))}"; fi
  printf '%s' "$s"
}

repeat() {  # repeat CHAR COUNT
  local i out=""
  for ((i = 0; i < $2; i++)); do out="$out$1"; done
  printf '%s' "$out"
}

fmt_time() {
  local s=$1
  if [ "$s" -ge 3600 ]; then printf '%dh %02dm' $((s / 3600)) $((s % 3600 / 60))
  elif [ "$s" -ge 60 ]; then printf '%dm %02ds' $((s / 60)) $((s % 60))
  else printf '%ds' "$s"; fi
}

# ver_ge ACTUAL MINIMUM  (numeric dotted versions, up to 3 parts)
ver_ge() {
  local IFS=. i x y
  local a=($1) b=($2)
  for i in 0 1 2; do
    x=${a[$i]:-0}; y=${b[$i]:-0}
    x=${x%%[!0-9]*}; y=${y%%[!0-9]*}
    [ -z "$x" ] && x=0; [ -z "$y" ] && y=0
    if [ "$x" -gt "$y" ]; then return 0; fi
    if [ "$x" -lt "$y" ]; then return 1; fi
  done
  return 0
}

# ------------------------------------------------------------------ boxes --
box_top() {  # box_top "Title"
  term_width
  local title=" $(fit "$(asc "$1")" $((W - 6))) "
  local rest=$((W - 3 - ${#title}))
  printf '%s┌─%s%s%s┐%s\n' "$C" "$B$title$N$C" "$(repeat ─ $rest)" "" "$N"
}
box_row() {  # box_row "text" [color]
  local inner=$((W - 4)) text
  text=$(fit "$(asc "$1")" $inner)
  printf '%s│%s %s%s%*s%s %s│%s\n' "$C" "$N" "${2:-}" "$text" $((inner - ${#text})) "" "$N" "$C" "$N"
}
box_pair() {  # box_pair "Label" "value" [value color]
  local inner=$((W - 4)) label value
  label=$(printf '%-10s' "$(asc "$1")")
  value=$(fit "$(asc "$2")" $((inner - 10)))
  printf '%s│%s %s%s%s%s%*s %s│%s\n' "$C" "$N" "$D$label$N" "${3:-}" "$value" "$N" $((inner - 10 - ${#value})) "" "$C" "$N"
}
box_path() {  # like box_pair, but trims the start of long paths
  local inner=$((W - 4)) label value
  label=$(printf '%-10s' "$(asc "$1")")
  value=$(fit_path "$(asc "$2")" $((inner - 10)))
  printf '%s│%s %s%s%*s %s│%s\n' "$C" "$N" "$D$label$N" "$value" $((inner - 10 - ${#value})) "" "$C" "$N"
}
box_bottom() { printf '%s└%s┘%s\n' "$C" "$(repeat ─ $((W - 2)))" "$N"; }

# ---------------------------------------------------------------- messages --
stage() {  # stage NUMBER "Title"
  term_width
  local head="[$1/5] $2"
  printf '\n%s%s%s %s%s%s\n' "$B" "$head" "$N" "$D" "$(repeat ─ $((W - ${#head} - 1)))" "$N"
  CURRENT_STAGE="$2"
}
# Wrap text to the terminal, indented to line up after a mark.
wrapped() {  # wrapped INDENT TEXT
  term_width
  printf '%s\n' "$(asc "$2")" | fold -s -w $((W - $1)) | sed "s/^/$(repeat ' ' "$1")/"
}
# A mark followed by text wrapped under itself: "  ✓ text..." / "    more text"
marked() {  # marked COLOR MARK TEXT
  term_width
  local first=1 l
  printf '%s\n' "$(asc "$3")" | fold -s -w $((W - 4)) | while IFS= read -r l; do
    if [ $first -eq 1 ]; then printf '  %s%s%s %s\n' "$1" "$2" "$N" "$l"; first=0
    else printf '    %s\n' "$l"; fi
  done
}
ok()   { marked "$G" "✓" "$1"; }
warn() { marked "$Y" "!" "$1"; }
bad()  { marked "$R" "✗" "$1"; }
info() { wrapped 4 "$1"; }
help_lines() {  # indented "how to fix" text, one argument per line
  local line
  for line in "$@"; do printf '%s' "$D"; wrapped 6 "$line"; printf '%s' "$N"; done
}

ask_yes() {  # ask_yes "Question?"   (default No)
  local reply
  printf '  %s?%s %s %s[y/N]%s ' "$C" "$N" "$1" "$D" "$N"
  read -r reply < /dev/tty || return 1
  case "$reply" in [Yy]|[Yy][Ee][Ss]) return 0 ;; *) return 1 ;; esac
}

pause_and_exit() {
  printf '\n%sPress Return to close this window.%s ' "$D" "$N"
  read -r _ < /dev/tty
  exit "$1"
}

notify() {  # notify "Title" "Message"
  osascript -e "display notification \"$2\" with title \"$1\" sound name \"Glass\"" >/dev/null 2>&1
}

# ------------------------------------------------------------- step runner --
# Run a command in the background with its output going to a log file, and
# show a spinner (or a progress bar for the compile step) until it finishes.
#   run_step "Label" LOGFILE MODE command args...     MODE: spin | compile
run_step() {
  local label="$1" log="$2" mode="$3"; shift 3
  local start now elapsed i=0 tick=0 rc count=0 expected=0 pct bar_w filled line shown lw makepct=""
  term_width
  lw=30; [ "$W" -lt 64 ] && lw=22
  start=$(date +%s)
  [ "$mode" = compile ] && [ -f "$CACHE/compile-count" ] && expected=$(cat "$CACHE/compile-count")
  printf '\n===== %s (%s) =====\n$ %s\n' "$label" "$(date)" "$*" >> "$log"
  ( "$@" ) >> "$log" 2>&1 &
  CURRENT_PID=$!
  printf '\033[?25l'
  shown=$(fit "$(asc "$label")" $lw)
  while kill -0 "$CURRENT_PID" 2>/dev/null; do
    now=$(date +%s); elapsed=$((now - start))
    if [ "$mode" = compile ]; then
      if [ $((tick % 5)) -eq 0 ]; then
        count=$(grep -c '^CompileC ' "$log" 2>/dev/null); count=${count:-0}
        # make prints its own "[ 42%]" progress; use it when it is there.
        makepct=$(grep -o '^\[ *[0-9]*%\]' "$log" 2>/dev/null | tail -n 1 | tr -dc '0-9')
      fi
      if [ -n "$makepct" ] || [ "$expected" -gt 0 ]; then
        if [ -n "$makepct" ]; then pct=$makepct; else pct=$((count * 100 / expected)); fi
        [ "$pct" -gt 99 ] && pct=99
        bar_w=$((W - lw - 22)); [ "$bar_w" -gt 30 ] && bar_w=30
        if [ "$bar_w" -ge 6 ]; then
          filled=$((pct * bar_w / 100))
          line=$(printf '%-*s %s%s%s%s %3d%%  %s' $lw "$shown" "$G" "$(repeat █ $filled)" "$D$(repeat ░ $((bar_w - filled)))" "$N" "$pct" "$(fmt_time $elapsed)")
        else
          line=$(printf '%-*s %3d%%  %s' $lw "$shown" "$pct" "$(fmt_time $elapsed)")
        fi
      else
        line=$(printf '%-*s %s files  %s' $lw "$shown" "$count" "$(fmt_time $elapsed)")
      fi
    else
      line=$(printf '%-*s %s' $lw "$shown" "$(fmt_time $elapsed)")
    fi
    printf '\r\033[K  %s%s%s %s' "$C" "${SPIN[$i]}" "$N" "$line"
    i=$(((i + 1) % 10)); tick=$((tick + 1))
    sleep 0.2
  done
  wait "$CURRENT_PID"; rc=$?
  CURRENT_PID=""
  printf '\033[?25h'
  elapsed=$(($(date +%s) - start))
  if [ "$mode" = compile ] && [ $rc -eq 0 ]; then
    count=$(grep -c '^CompileC ' "$log" 2>/dev/null); count=${count:-0}
    [ "$count" -gt "$expected" ] && echo "$count" > "$CACHE/compile-count"
  fi
  if [ $rc -eq 0 ]; then
    printf '\r\033[K  %s✓%s %-*s %s%s%s\n' "$G" "$N" $lw "$shown" "$D" "$(fmt_time $elapsed)" "$N"
  else
    printf '\r\033[K  %s✗%s %-*s %sfailed after %s%s\n' "$R" "$N" $lw "$shown" "$R" "$(fmt_time $elapsed)" "$N"
  fi
  return $rc
}

# The last ~40 lines that matter from a failed log, plus where the log is.
show_failure() {  # show_failure LOGFILE [lines]
  local log="$1" n="${2:-40}" lines section
  term_width
  # Only the output of the step that failed (after the last ===== marker).
  section=$(awk '/^===== /{buf=""; next} /^\$ /{next} {buf=buf $0 "\n"} END{printf "%s", buf}' "$log")
  # Lines that look like errors (not banners such as OpenSSL's *** boxes),
  # then always the last lines of output, where the actual failure usually is.
  lines=$(printf '%s\n' "$section" | grep -v -E '^[[:space:]]*\*\*\*' \
          | grep -E -i '(error|fatal|failed|not found|cannot|can.t |no such|denied|\*\* )' \
          | grep -v -E -i '(warning:|-- Performing Test|-- Check |WARNING_AS_ERROR|-Werror|-Wno-error)' | tail -n 20)
  if [ -n "$lines" ]; then
    printf '\n  %sError lines:%s\n' "$B" "$N"
    printf '%s' "$R"; printf '%s\n' "$(asc "$lines")" | fold -w $((W - 4)) | sed 's/^/    /'; printf '%s' "$N"
  fi
  printf '\n  %sLast lines of output:%s\n' "$B" "$N"
  printf '%s' "$D"; asc "$(printf '%s\n' "$section" | grep -v '^[[:space:]]*$' | tail -n 15)" | fold -w $((W - 4)) | sed 's/^/    /'; printf '\n%s' "$N"
  printf '\n  %sFull log:%s\n' "$B" "$N"; wrapped 4 "$log"
}

on_interrupt() {
  if [ -n "$CURRENT_PID" ]; then
    pkill -TERM -P "$CURRENT_PID" 2>/dev/null
    kill -TERM "$CURRENT_PID" 2>/dev/null
  fi
  printf '\033[?25h\n\n  %sStopped.%s Nothing outside this folder was changed. Run it again to continue.\n' "$Y" "$N"
  exit 130
}
trap on_interrupt INT TERM

fail_stage() {  # fail_stage "Why"  -> summary, notification, exit
  FAILED_AT="$CURRENT_STAGE"
  printf '\n  %s%s%s\n' "$R$B" "$1" "$N"
  summary
  pause_and_exit 1
}

# ================================================================= stage 1 ==
check_machine() {
  stage 1 "Check this machine"
  local problems=0 v arch kb gb dev out xcode_app cm

  # Operating system
  if [ "$(uname -s)" != "Darwin" ]; then bad "This builder is for macOS."; fail_stage "Unsupported system."; fi
  v=$(sw_vers -productVersion)
  if ver_ge "$v" "$MIN_MACOS"; then ok "macOS $v"
  else bad "macOS $v is too old (need $MIN_MACOS or newer)"; help_lines "Update macOS in System Settings > General > Software Update."; problems=1; fi

  # CPU architecture
  arch=$(uname -m)
  if [ "$(sysctl -n sysctl.proc_translated 2>/dev/null)" = "1" ]; then
    warn "Terminal is running under Rosetta (Intel mode)"
    help_lines "It will still work, but is slower. In Finder, select Terminal > Get Info and untick 'Open using Rosetta'."
  elif [ "$arch" = "arm64" ]; then ok "Apple Silicon (arm64)"
  else warn "Intel Mac ($arch): supported, but this builder is tuned for Apple Silicon"; fi

  # Folder path
  case "$HERE" in
    *" "*) bad "This folder's path contains a space"
           help_lines "The build tools break on paths with spaces. Move this folder somewhere like ~/Builds/OBSMoonlightPlug and run it again." \
                      "Current folder: $HERE"
           problems=1 ;;
    *) ok "Folder: $(fit_path "$HERE" 50)" ;;
  esac

  # Free disk space
  kb=$(df -Pk "$HERE" | awk 'NR==2 {print $4}')
  gb=$((kb / 1024 / 1024))
  if [ "$gb" -ge "$MIN_DISK_GB" ]; then ok "Free disk space: $gb GB"
  else bad "Only $gb GB free (need at least $MIN_DISK_GB GB)"
       help_lines "The first build downloads the OBS SDK and dependencies and compiles OpenSSL. Free up space and run again."
       problems=1; fi

  # Compiler. Apple's Command Line Tools are enough; full Xcode also works.
  out=$(clang --version 2>&1)
  if [ $? -ne 0 ]; then
    if printf '%s' "$out" | grep -qi license; then
      warn "The Xcode license has not been accepted yet (the selected Xcode needs it)"
      if ask_yes "Accept it now? (runs: sudo xcodebuild -license accept, asks for your password)"; then
        sudo xcodebuild -license accept
      fi
    elif ! xcode-select -p >/dev/null 2>&1; then
      warn "Apple's Command Line Tools are not installed"
      info "They are a free download from Apple (about 1-2 GB) with the compiler, git, make and python3. Full Xcode is not needed."
      if ask_yes "Open Apple's installer for them now? (no password needed)"; then
        xcode-select --install >/dev/null 2>&1
        info "Click Install in the window that opens. When it finishes, double-click this builder again."
      fi
    fi
    out=$(clang --version 2>&1)
  fi
  if [ $? -eq 0 ]; then
    dev=$(xcode-select -p 2>/dev/null)
    case "$dev" in
      */CommandLineTools*) ok "$(printf '%s' "$out" | head -n 1 | sed 's/ (.*//') (Command Line Tools)" ;;
      *) ok "$(printf '%s' "$out" | head -n 1 | sed 's/ (.*//') (Xcode)" ;;
    esac
    if xcrun --show-sdk-path >/dev/null 2>&1; then ok "macOS SDK $(xcrun --show-sdk-version 2>/dev/null)"
    else bad "The macOS SDK was not found"
         help_lines "Reinstall the Command Line Tools: run 'xcode-select --install' in Terminal, then run this builder again."
         problems=1; fi
    xcodebuild -version >/dev/null 2>&1 && HAVE_XCODE=1
  else
    bad "No working C/C++ compiler (Apple's Command Line Tools)"
    help_lines "Run this in Terminal:  xcode-select --install" \
               "Click Install, wait for it to finish, then double-click this builder again. Full Xcode is not needed."
    problems=1
  fi

  # Tools that come with the Command Line Tools / macOS
  local tool tools_ok=1
  for tool in git python3 perl make curl tar shasum lipo codesign otool ditto; do
    if command -v "$tool" >/dev/null 2>&1 && { [ "$tool" != python3 ] || python3 -c 'pass' >/dev/null 2>&1; }; then :
    else
      bad "$tool is missing"
      help_lines "$tool comes with Apple's Command Line Tools. Run: xcode-select --install"
      problems=1; tools_ok=0
    fi
  done
  [ $tools_ok -eq 1 ] && ok "git $(git --version | awk '{print $3}'), python3 $(python3 -c 'import platform;print(platform.python_version())' 2>/dev/null), make, perl"

  # Internet access
  if [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 https://github.com 2>/dev/null)" != "000" ]; then
    ok "Internet access to github.com"
    ONLINE=1
  else
    ONLINE=0
    if [ -d "$SRC/.git" ] && [ -d "$SRC/.deps" ]; then
      warn "No internet: building the source already downloaded here"
    else
      bad "No internet access to github.com"
      help_lines "The first run downloads the project, the OBS SDK and its dependencies. Connect to the internet and run again."
      problems=1
    fi
  fi

  # CMake: use a suitable one already installed, else a private copy in tools/
  CMAKE_BIN=""
  cm="$TOOLS/cmake-$CMAKE_VERSION-macos-universal/CMake.app/Contents/bin"
  if [ -x "$cm/cmake" ]; then CMAKE_BIN="$cm"
  elif command -v cmake >/dev/null 2>&1 && ver_ge "$(cmake --version | head -n 1 | awk '{print $3}')" "$MIN_CMAKE"; then
    CMAKE_BIN="$(dirname "$(command -v cmake)")"
  elif [ "$ONLINE" = 1 ]; then
    warn "CMake $MIN_CMAKE+ not found"
    info "The builder can download CMake $CMAKE_VERSION into this folder (tools/). Nothing is installed system-wide."
    if ask_yes "Download CMake $CMAKE_VERSION now (about 60 MB)?"; then
      mkdir -p "$TOOLS/downloads" "$LOGS"
      local tarball="$TOOLS/downloads/cmake-$CMAKE_VERSION-macos-universal.tar.gz"
      if [ ! -f "$tarball" ] || [ "$(shasum -a 256 "$tarball" | awk '{print $1}')" != "$CMAKE_SHA256" ]; then
        run_step "Downloading CMake" "$LOGS/1-cmake.log" spin \
          curl -fL --retry 3 -o "$tarball" "https://github.com/Kitware/CMake/releases/download/v$CMAKE_VERSION/cmake-$CMAKE_VERSION-macos-universal.tar.gz"
      fi
      if [ "$(shasum -a 256 "$tarball" 2>/dev/null | awk '{print $1}')" = "$CMAKE_SHA256" ]; then
        run_step "Unpacking CMake" "$LOGS/1-cmake.log" spin tar -xzf "$tarball" -C "$TOOLS" && CMAKE_BIN="$cm"
      else
        bad "CMake download failed its checksum check"; mv -f "$tarball" "$tarball.bad" 2>/dev/null
      fi
    fi
  fi
  if [ -n "$CMAKE_BIN" ] && [ -x "$CMAKE_BIN/cmake" ]; then
    export PATH="$CMAKE_BIN:$PATH"
    ok "CMake $(cmake --version | head -n 1 | awk '{print $3}')"
  else
    bad "CMake $MIN_CMAKE or newer is required"
    help_lines "Run this builder again and answer y to download a private copy, or install it from https://cmake.org/download/"
    problems=1
  fi

  # OBS: building without Xcode links the libobs inside the installed OBS.app.
  local obs_ok=0 libobs="/Applications/OBS.app/Contents/Frameworks/libobs.framework/Versions/A/libobs"
  if [ -d /Applications/OBS.app ]; then
    OBS_VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' /Applications/OBS.app/Contents/Info.plist 2>/dev/null)
    if ! ver_ge "$OBS_VERSION" "$MIN_OBS"; then
      warn "OBS $OBS_VERSION is installed; OBS $MIN_OBS or newer is needed"
    elif [ ! -f "$libobs" ] || ! lipo -archs "$libobs" 2>/dev/null | grep -qw "$ARCH"; then
      warn "The installed OBS $OBS_VERSION is not the $ARCH version"
    else
      ok "OBS $OBS_VERSION installed ($ARCH)"
      obs_ok=1
    fi
  else
    warn "OBS is not installed in /Applications"
  fi
  if [ $obs_ok -eq 1 ]; then
    BUILD_MODE=clt
    ok "Build mode: Command Line Tools, $ARCH, against your OBS $OBS_VERSION"
  elif [ $HAVE_XCODE -eq 1 ]; then
    BUILD_MODE=xcode
    ok "Build mode: Xcode (universal), since a suitable OBS is not installed"
    if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
      warn "Xcode needs to finish its first-launch setup"
      if ask_yes "Run it now? (runs: sudo xcodebuild -runFirstLaunch, asks for your password)"; then
        sudo xcodebuild -runFirstLaunch
      else problems=1; fi
    fi
  else
    bad "OBS $MIN_OBS+ for $ARCH must be installed to build without Xcode"
    help_lines "Install OBS from https://obsproject.com/download (macOS, Apple Silicon) into Applications, then run this builder again." \
               "The plugin is compiled against the OBS you will run it in."
    problems=1
  fi

  [ $problems -eq 0 ] || fail_stage "Fix the items marked ✗ above, then double-click the builder again."
}

# ================================================================= stage 2 ==
get_source() {
  stage 2 "Get or update the source"
  local old="" new subject date count
  if [ -d "$SRC" ] && [ ! -d "$SRC/.git" ]; then
    warn "source/ is incomplete (an earlier download was interrupted); setting it aside"
    mv "$SRC" "$HERE/source.incomplete-$RUN_ID"
  fi
  if [ ! -d "$SRC/.git" ]; then
    [ "$ONLINE" = 1 ] || fail_stage "No internet and no source downloaded yet."
    run_step "Cloning the project" "$LOGS/2-source.log" spin \
      git clone --branch "$BRANCH" --recurse-submodules "$REPO_URL" "$SRC" \
      || { show_failure "$LOGS/2-source.log"; fail_stage "Could not download the project."; }
  else
    old=$(git -C "$SRC" rev-parse HEAD 2>/dev/null)
    if [ "$ONLINE" = 1 ] && [ "$BRANCH" != "main" ] && ! git -C "$SRC" ls-remote --exit-code --heads origin "$BRANCH" >/dev/null 2>&1; then
      warn "Branch $BRANCH is no longer on GitHub (it was probably merged); building main"
      BRANCH="main"
    fi
    if [ "$ONLINE" = 1 ]; then
      run_step "Fetching updates" "$LOGS/2-source.log" spin \
        git -C "$SRC" fetch --prune origin "+refs/heads/$BRANCH:refs/remotes/origin/$BRANCH" \
        || { show_failure "$LOGS/2-source.log"; fail_stage "Could not fetch updates."; }
      # Keep (never lose) any edits made inside source/ before resetting.
      if [ -n "$(git -C "$SRC" status --porcelain --untracked-files=no)" ]; then
        git -C "$SRC" stash push -m "builder auto-save $RUN_ID" >> "$LOGS/2-source.log" 2>&1
        warn "Your edits in source/ were saved with git stash ('builder auto-save $RUN_ID')"
      fi
      run_step "Updating to latest commit" "$LOGS/2-source.log" spin \
        sh -c 'git -C "$1" checkout -q -B "$2" "origin/$2" && git -C "$1" reset -q --hard "origin/$2" && git -C "$1" submodule sync -q --recursive && git -C "$1" submodule update -q --init --recursive' _ "$SRC" "$BRANCH" \
        || { show_failure "$LOGS/2-source.log"; fail_stage "Could not update the source."; }
    fi
  fi
  new=$(git -C "$SRC" rev-parse HEAD)
  COMMIT=$(git -C "$SRC" rev-parse --short HEAD)
  subject=$(git -C "$SRC" log -1 --format=%s)
  date=$(git -C "$SRC" log -1 --format=%cd --date=short)
  VERSION=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' "$SRC/buildspec.json" 2>/dev/null || echo "?")
  ok "Version $VERSION, branch $BRANCH"
  ok "Commit $COMMIT ($date): $subject"
  if [ -z "$old" ]; then
    info "First download."
  elif [ "$old" = "$new" ]; then
    info "Already up to date (no new commits since the last run)."
  else
    count=$(git -C "$SRC" rev-list --count "$old..$new" 2>/dev/null || echo "?")
    info "Updated from $(printf '%.7s' "$old") to $COMMIT: $count new commit(s):"
    git -C "$SRC" log --format='%h %s' -n 5 "$old..$new" 2>/dev/null | while IFS= read -r l; do
      printf '      %s%s%s\n' "$D" "$(fit "$(asc "$l")" $((W - 6)))" "$N"
    done
  fi
}

# ================================================================= stage 3 ==
build() {
  stage 3 "Build"
  local built product jobs
  jobs=$(sysctl -n hw.ncpu)
  mkdir -p "$CACHE" "$OUT"
  local preset build_dir archs configure_label stamp
  if [ "$BUILD_MODE" = clt ]; then
    preset=macos-clt; build_dir=build_macos_clt; archs="$ARCH"; configure_label="Configure + OBS headers"
  else
    preset=macos; build_dir=build_macos; archs="arm64,x86_64"; configure_label="Configure + build OBS SDK"
  fi
  stamp="$(git -C "$SRC" rev-parse HEAD) $BUILD_MODE $OBS_VERSION"
  if [ -f "$CACHE/last-good-build" ] && [ "$(cat "$CACHE/last-good-build")" = "$stamp" ] && [ -d "$OUT/$PLUGIN_NAME" ]; then
    ok "This commit was already built successfully: $(fit_path "$OUT/$PLUGIN_NAME" 40)"
    if ! ask_yes "Build it again anyway?"; then BUILD_REUSED=1; return 0; fi
  fi
  cd "$SRC" || fail_stage "Source folder missing."
  info "Full output goes to $LOGS/3-build.log. The first build takes a while; later runs only rebuild what changed."
  run_step "OpenSSL (cached after 1st run)" "$LOGS/3-build.log" spin bash scripts/build-crypto-macos.sh \
    || { show_failure "$LOGS/3-build.log"; fail_stage "The OpenSSL step failed."; }
  if [ "$BUILD_MODE" = clt ]; then
    run_step "$configure_label" "$LOGS/3-build.log" spin \
      cmake --preset macos-clt -DOBS_APP_PATH=/Applications/OBS.app -DCMAKE_OSX_ARCHITECTURES="$ARCH" \
        -DOPENSSL_ROOT_DIR="$SRC/.deps/openssl-universal" -DOPENSSL_USE_STATIC_LIBS=ON \
        -DRECEIVER_BUILD_TESTS=OFF -DCMAKE_COMPILE_WARNING_AS_ERROR=OFF \
      || { show_failure "$LOGS/3-build.log"; fail_stage "Configuring the build failed."; }
  else
    run_step "$configure_label" "$LOGS/3-build.log" spin \
      cmake --preset macos \
        -DOPENSSL_ROOT_DIR="$SRC/.deps/openssl-universal" -DOPENSSL_USE_STATIC_LIBS=ON \
        -DRECEIVER_BUILD_TESTS=OFF -DCMAKE_COMPILE_WARNING_AS_ERROR=OFF \
      || { show_failure "$LOGS/3-build.log"; fail_stage "Configuring the build failed."; }
  fi
  run_step "Compile ($(printf '%s' "$archs" | sed 's/,/ + /'))" "$LOGS/3-build.log" compile \
    cmake --build --preset "$preset" --parallel "$jobs" \
    || { show_failure "$LOGS/3-build.log"; fail_stage "Compiling failed."; }
  product=$(find "$build_dir" -maxdepth 1 -name "$PLUGIN_NAME" -type d | head -n 1)
  [ -n "$product" ] || product=$(find "$build_dir" -maxdepth 3 -name "$PLUGIN_NAME" -type d | head -n 1)
  [ -n "$product" ] || { bad "The build finished but $PLUGIN_NAME was not found"; fail_stage "Build output missing."; }
  rm -rf "${OUT:?}/$PLUGIN_NAME"
  run_step "Bundle libraries + sign" "$LOGS/3-build.log" spin \
    sh -c 'ditto "$1" "$2" && python3 scripts/bundle-runtimes.py "$2" .deps --archs "$3"' _ "$product" "$OUT/$PLUGIN_NAME" "$archs" \
    || { show_failure "$LOGS/3-build.log"; fail_stage "Bundling or signing failed."; }
  echo "$stamp" > "$CACHE/last-good-build"
  cd "$HERE" || true
}

# ================================================================= stage 4 ==
# Each test: run_test "Name" command...   (output saved per test, run continues on failure)
run_test() {
  local name="$1"; shift
  local log="$LOGS/4-test-$((TESTS_TOTAL + 1)).log" start rc
  TESTS_TOTAL=$((TESTS_TOTAL + 1))
  start=$(date +%s)
  ( "$@" ) > "$log" 2>&1; rc=$?
  term_width
  if [ $rc -eq 0 ]; then
    TESTS_PASSED=$((TESTS_PASSED + 1))
    local nw=$((W - 14)); [ "$nw" -gt 40 ] && nw=40
    printf '  %s✓%s %-*s %s%s%s\n' "$G" "$N" $nw "$(fit "$name" $nw)" "$D" "$(fmt_time $(($(date +%s) - start)))" "$N"
  else
    TESTS_FAILED_NAMES="$TESTS_FAILED_NAMES, $name"
    printf '  %s✗%s %s\n' "$R" "$N" "$(fit "$name" $((W - 4)))"
    printf '%s' "$R"; asc "$(tail -n 12 "$log")" | fold -w $((W - 6)) | sed 's/^/      /'; printf '\n%s' "$N"
    printf '      %sLog: %s%s\n' "$D" "$(fit_path "$log" $((W - 11)))" "$N"
  fi
}

test_libraries_bundled() {  # no reference to Homebrew, /usr/local, home or build folders
  local f ref found=""
  while IFS= read -r f; do
    file "$f" | grep -q 'Mach-O' || continue
    # Indented lines are references; "path (architecture x):" lines are headers.
    for ref in $(otool -L "$f" | grep -E '^[[:space:]]' | awk '{print $1}' | grep -v -x -F "$(otool -D "$f" 2>/dev/null | tail -n +2)"); do
      case "$ref" in
        /opt/homebrew/*|/usr/local/*|/Users/*|"$SRC"/*) found="$found$f -> $ref"$'\n' ;;
      esac
    done
  done < <(find "$OUT/$PLUGIN_NAME/Contents" -type f \( -perm -0100 -o -name '*.dylib' \))
  if [ -n "$found" ]; then printf 'Libraries outside the bundle:\n%s' "$found"; return 1; fi
  echo "All library references are inside the bundle, OBS or macOS."
}

has_archs() {  # has_archs FILE ARCH...   (lipo -archs works with every lipo version)
  local file="$1" found arch; shift
  found=" $(lipo -archs "$file" 2>&1) "
  echo "$file:$found"
  for arch in "$@"; do
    case "$found" in *" $arch "*) ;; *) echo "missing $arch"; return 1 ;; esac
  done
}

test_obs_compatible() {
  local v
  [ -d /Applications/OBS.app ] || { echo "OBS.app not found in /Applications"; return 1; }
  v=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' /Applications/OBS.app/Contents/Info.plist)
  echo "OBS $v"
  ver_ge "$v" "$MIN_OBS" || { echo "OBS $MIN_OBS or newer is required"; return 1; }
  lipo -archs /Applications/OBS.app/Contents/MacOS/OBS | tee /dev/stderr | grep -q "$(uname -m)" \
    || { echo "Installed OBS does not include $(uname -m)"; return 1; }
}

run_tests() {
  stage 4 "Run tests"
  local exe="$OUT/$PLUGIN_NAME/Contents/MacOS/obs-gamestream-receiver"
  run_test "Receive-only audit (repo test)" python3 "$SRC/tests/audit_receive_only.py"
  run_test "Plugin signature is valid" codesign --verify --deep --strict --verbose=2 "$OUT/$PLUGIN_NAME"
  if [ "$BUILD_MODE" = clt ]; then
    run_test "Binary is $ARCH" has_archs "$exe" "$ARCH"
  else
    run_test "Universal binary (arm64 + x86_64)" has_archs "$exe" arm64 x86_64
  fi
  run_test "Libraries bundled (no Homebrew paths)" test_libraries_bundled
  run_test "Repo scripts parse" sh -c 'for f in "$1"/scripts/*.sh "$1"/scripts/macos/*.command; do [ -f "$f" ] || continue; echo "$f"; bash -n "$f" || exit 1; done' _ "$SRC"
  run_test "Works with installed OBS" test_obs_compatible
  if [ -f "$SRC/scripts/macos-load-test.sh" ] && [ -d /Applications/OBS.app ]; then
    run_test "Loads into your OBS (real libobs)" bash "$SRC/scripts/macos-load-test.sh" "$OUT/$PLUGIN_NAME" /Applications/OBS.app "$CACHE/load-test"
  fi
  info "The C++ unit tests run on GitHub's Linux build; they are not built for macOS."
}

# ================================================================= stage 5 ==
summary() {
  local total=$(($(date +%s) - START_TIME)) status color
  if [ -n "$FAILED_AT" ]; then status="FAILED at: $FAILED_AT"; color="$R"
  elif [ "$TESTS_PASSED" -lt "$TESTS_TOTAL" ]; then status="Built, but some tests failed"; color="$Y"; RESULT="tests"
  else status="Success"; color="$G"; RESULT="ok"; fi
  stage 5 "Summary"
  box_top "$PROJECT_TITLE build summary"
  box_pair "Result" "$status" "$color$B"
  box_pair "Version" "$VERSION"
  box_pair "Branch" "$BRANCH"
  box_pair "Commit" "$COMMIT"
  if [ "$BUILD_MODE" = clt ]; then box_pair "Mode" "Command Line Tools, $ARCH, OBS $OBS_VERSION"
  elif [ "$BUILD_MODE" = xcode ]; then box_pair "Mode" "Xcode, universal (arm64 + x86_64)"; fi
  if [ -z "$FAILED_AT" ]; then
    box_path "Output" "$OUT/$PLUGIN_NAME"
    box_pair "Tests" "$TESTS_PASSED of $TESTS_TOTAL passed${TESTS_FAILED_NAMES:+ (failed${TESTS_FAILED_NAMES#,})}"
  fi
  box_pair "Time" "$(fmt_time $total)${BUILD_REUSED:+ (reused previous build)}"
  box_path "Logs" "$LOGS"
  box_bottom
  case "$RESULT" in
    ok) notify "$PROJECT_TITLE built" "Version $VERSION ($COMMIT): all $TESTS_TOTAL tests passed" ;;
    tests) notify "$PROJECT_TITLE built with test failures" "$TESTS_PASSED of $TESTS_TOTAL tests passed" ;;
    *) notify "$PROJECT_TITLE build failed" "Failed at: $FAILED_AT. See the Terminal window." ;;
  esac
}

install_into_obs() {
  local dir="$HOME/Library/Application Support/obs-studio/plugins"
  local backups="$HOME/Library/Application Support/obs-studio/plugin-backups" backup
  if pgrep -x OBS >/dev/null; then
    if ask_yes "OBS is open. Quit it now to install? (save your work in OBS first)"; then
      osascript -e 'quit app "OBS"' >/dev/null 2>&1
      local n; for n in $(seq 1 30); do pgrep -x OBS >/dev/null || break; sleep 1; done
    fi
    pgrep -x OBS >/dev/null && { bad "OBS is still open; not installed."; return 1; }
  fi
  mkdir -p "$dir" || { bad "Could not create $dir"; return 1; }
  if [ -d "$dir/$PLUGIN_NAME" ]; then
    mkdir -p "$backups"
    backup="$backups/obs-gamestream-receiver-$RUN_ID.plugin"
    mv "$dir/$PLUGIN_NAME" "$backup" && ok "Previous version moved to plugin-backups/"
  fi
  ditto "$OUT/$PLUGIN_NAME" "$dir/$PLUGIN_NAME" || { bad "Copy failed"; return 1; }
  codesign --verify --deep --strict "$dir/$PLUGIN_NAME" 2>/dev/null || { bad "Installed copy failed its signature check"; return 1; }
  ok "Installed into OBS's plugins folder"
  info "In OBS: + > GameStream Receiver (Moonlight 6.2). The first connection asks for Local Network access: choose Allow."
  if [ -d /Applications/OBS.app ] && ask_yes "Open OBS now?"; then open -a OBS; fi
}

offer_next() {
  [ -d "$OUT/$PLUGIN_NAME" ] || return
  term_width
  printf '\n  %sWhat next?%s\n' "$B" "$N"
  if [ "$W" -ge 60 ]; then
    printf '    %s[i]%s install into OBS   %s[f]%s show in Finder   %s[q]%s quit\n' "$C" "$N" "$C" "$N" "$C" "$N"
  else
    printf '    %s[i]%s install into OBS\n    %s[f]%s show in Finder\n    %s[q]%s quit\n' "$C" "$N" "$C" "$N" "$C" "$N"
  fi
  printf '  %s>%s ' "$C" "$N"
  local choice; read -r choice < /dev/tty
  case "$choice" in
    [Ii]*) install_into_obs ;;
    [Ff]*) open -R "$OUT/$PLUGIN_NAME" ;;
  esac
}

prune_logs() {  # keep the 10 most recent runs (only inside this folder)
  local d
  ls -1dt "$HERE"/logs/2*/ 2>/dev/null | tail -n +11 | while IFS= read -r d; do
    d="${d%/}"
    [ -L "$d" ] && continue
    case "$d" in "$HERE"/logs/2*) rm -rf "$d" ;; esac
  done
}

# ==================================================================== main ==
# Which branch to build: the one set above, else the one source/ is already
# on, else main.
resolve_branch() {
  if [ -z "$BRANCH" ] && [ -d "$SRC/.git" ]; then
    BRANCH=$(git -C "$SRC" rev-parse --abbrev-ref HEAD 2>/dev/null)
  fi
  [ -z "$BRANCH" ] || [ "$BRANCH" = "HEAD" ] && BRANCH="main"
}

# Replace this builder with the newer copy that ships in the project, then
# restart it, so it never has to be downloaded again.
self_update() {
  local me="$HERE/$(basename "$0")" repo_copy="$SRC/scripts/macos/Build-OBSMoonlightPlug.command"
  [ "$UPDATED" = 1 ] && return 0
  [ -f "$repo_copy" ] || return 0
  cmp -s "$repo_copy" "$me" && return 0
  if ! bash -n "$repo_copy" 2>/dev/null; then
    warn "The project's newer builder has a problem; keeping this version"
    return 0
  fi
  if cp "$repo_copy" "$me.new" && chmod 755 "$me.new" && mv -f "$me.new" "$me"; then
    ok "Builder updated to the newest version from the project; restarting it"
    exec bash "$me" --updated
  fi
  rm -f "$me.new"
  warn "Could not update the builder; continuing with this version"
}

main() {
  [ "${1:-}" = "--updated" ] && UPDATED=1
  cd "$HERE" || exit 1
  resolve_branch
  mkdir -p "$LOGS" "$CACHE"
  ln -sfn "$LOGS" "$HERE/logs/latest" 2>/dev/null
  printf '\n'
  box_top "$PROJECT_TITLE one-click builder"
  box_row "$PROJECT_SUBTITLE" "$B"
  box_row "Branch $BRANCH, from github.com/th3d3ck3r" "$D"
  box_row "Everything stays in this folder. Ctrl-C stops safely." "$D"
  box_bottom
  check_machine
  get_source
  self_update
  build
  run_tests
  summary
  offer_next
  prune_logs
  pause_and_exit 0
}

main "$@"
