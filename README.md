# GameStream Receiver for OBS — 0.1.0 preview

Receive Sunshine, Apollo or Vibepollo video and audio directly as an OBS source. All controls stay inside OBS; no separate Moonlight playback window is created. This is an experimental source package, not an install-ready release.

## Current status

The full module compiles and links on Linux, including the pinned static Opus fallback. Headless tests pass for H.264, HEVC Main10/PQ output and luminance metadata, Opus stereo, timestamps, invalid settings, malformed packets and receive-only guards. The native pipeline builds Windows x64 and universal Mac (Intel + Apple Silicon) packages. A downloadable preview is published only after both native builds and the Linux tests succeed. Loading in native OBS, hardware decode, pairing and live host recording require device testing.

The latest changes (Moonlight-style pairing, frame pacing, connection fixes and the Mac build script) passed syntax checks and a pacing simulation but have not yet been compiled natively or tested against a live host. Mac (Apple Silicon) is the primary test platform.

The transport and pairing code are pinned to Moonlight v6.2.0. OBS owns rendering. Moonlight's standalone Metal/libplacebo renderer and desktop-specific Mac features are not embedded. See docs/UPSTREAM.md for exact revisions and adaptations.

## Features

- Moonlight-style pairing: click Pair and a new random PIN appears in a small window to enter on the host. Pairing is remembered per host ID, so an IP change does not require pairing again. App selection or automatic Desktop lookup.
- Resolution presets and custom even dimensions up to 7680×4320; 1–240 FPS; 0.5–300 Mbps.
- Auto, H.264, HEVC or AV1 negotiation; automatic, required hardware or software decode.
- D3D11VA on Windows and VideoToolbox on macOS where available. Hardware frames are copied to system memory for OBS; this is not a zero-copy pipeline.
- SDR NV12 and 10-bit HDR P010/PQ with luminance metadata; HDR requires host/decoder support and HDR OBS recording configuration.
- Stereo, 5.1 or 7.1 audio, host audio playback toggle, buffer and audio offset controls.
- Steady frame pacing on the local clock (receive buffering smooths network jitter), audio kept on the same clock.
- LAN/remote network selection, automatic reconnect and an optional disconnect-when-hidden setting. Stream setting changes apply on the next Connect; buffering and audio offset apply immediately.
- Connect/disconnect controls and status in Source Properties. One active stream per OBS process for now (see Roadmap).

## Build and install on your Mac

Full Xcode is **not** required. With OBS 31+ installed in /Applications, Apple's Command Line Tools are enough (`xcode-select --install`): the `macos-clt` preset builds for your Mac's chip against the libobs inside your OBS.app, using OBS's headers from the pinned OBS source. OBS itself only builds with Xcode, so this mode links the installed OBS instead of building it. Without OBS installed, full Xcode builds the universal plugin with the `macos` preset.

The easiest route is the one-click builder, [`scripts/macos/Build-OBSMoonlightPlug.command`](scripts/macos/Build-OBSMoonlightPlug.command): download that one file into an empty folder (no spaces in its path) and double-click it. It checks the machine, clones or updates the project, builds, runs the tests (including loading the plugin into your OBS's libobs) and offers to install. From a checkout you can also run:

```sh
bash scripts/build-mac.sh
```

It checks every dependency first, picks the build mode, signs the plugin, asks before quitting OBS, backs up any previous copy to `~/Library/Application Support/obs-studio/plugin-backups/`, and installs to `~/Library/Application Support/obs-studio/plugins/`. Its output is saved to `build-mac.log`. To check that a built plugin loads into a real OBS: `bash scripts/macos-load-test.sh <plugin> /Applications/OBS.app <work folder>`.

## Build Windows and Mac packages

This project lives at [th3d3ck3r/OBSMoonlightPlug](https://github.com/th3d3ck3r/OBSMoonlightPlug). In [Actions](https://github.com/th3d3ck3r/OBSMoonlightPlug/actions), run **Receiver native builds**, or push a commit to start a build. Successful jobs upload Windows x64 and Mac universal artifacts. No GitHub secrets or Apple signing account are required for these development builds. Mac bundles are ad-hoc signed, not notarized. Build failures must be resolved before treating the artifacts as usable releases.

Windows uses Visual Studio 2022 and static OpenSSL through vcpkg. Mac builds OpenSSL 3.5.8 for both architectures. The OBS template fetches the dependency versions pinned in buildspec.json (OBS 31.1.1 and OBS dependency set 2025-07-11). Media libraries are bundled recursively by scripts/bundle-runtimes.py; Qt and libobs come from installed OBS. Native compatibility with a specific OBS installation must be checked.

## Recommended settings

- OBS canvas at 60 FPS with 60 FPS streams. Keep **Receive buffering** around 50 ms: it smooths network jitter. 0 gives the lowest delay but no smoothing.
- HEVC on Apple Silicon (hardware decoded on every M-series chip; hardware AV1 decode needs M3 or later).
- About 20 Mbps for 1080p60 (the Balanced preset) and 30–40 Mbps for 1440p60.
- Wired Ethernet for hosts and the recording computer where possible.
- Sunshine host: set its display to 60 Hz or 120 Hz (an exact multiple of 60). Vibepollo host: enable its frame limiting, and check how its virtual display behaves when OBS connects.
- macOS asks whether OBS may use the local network the first time it connects: choose Allow.

## Pairing

Pairing works like Moonlight. Click **Pair with host** and a small window shows a new random four-digit PIN. Enter it on the host's web page (its PIN / pairing page; you can name the receiver there). The window closes when pairing finishes; Cancel stops it. Each host is paired once and remembered by the host's own ID, so a changed IP address or using the host's name instead of its IP does not require pairing again. **Unpair this host** forgets the pairing on this computer; remove the receiver in the host's web page to forget it there too.

## Install a successful native build

Close OBS first and keep every bundled runtime library alongside the plugin.

**Windows:** Copy the artifact's obs-gamestream-receiver directory into `%ProgramData%\obs-studio\plugins\`. It should contain `bin\64bit\obs-gamestream-receiver.dll` and its data directory. Relaunch OBS. Do not install the Linux .so on Windows.

**Mac:** Unzip the download (it may contain a second zip; unzip that too), then double-click **Install.command**. It asks before quitting OBS, backs up any older copy to `~/Library/Application Support/obs-studio/plugin-backups/`, copies the plugin to `~/Library/Application Support/obs-studio/plugins/` and clears the macOS download quarantine. Because the installer is not notarized, macOS may refuse to open it the first time: right-click it and choose **Open**, or allow it in System Settings → Privacy & Security. To install by hand instead, copy `obs-gamestream-receiver.plugin` into that plugins folder.

If the source is missing, check OBS Help → Log Files → View Current Log for GameStream Receiver errors. Remove the installed plugin folder to uninstall.

## First connection

1. On the source PC, start Sunshine, Apollo or Vibepollo and make sure its Desktop/app entry and video/audio capture work. Keep both computers on your LAN for the first test.
2. In OBS on the recording computer, add **GameStream Receiver (Moonlight 6.2)**.
3. Enter the host address (without https:// or a path). Leave HTTP port at 47989 unless you changed the host configuration.
4. Click **Pair with host**. A small window shows a four-digit PIN; enter it on the host's web page (its PIN / pairing page) within about a minute. The window closes itself when pairing finishes. You only pair once per host.
5. The host's app list loads after pairing (use **Refresh host apps** later if it changes). Choose Desktop or an app, and start with Balanced 1080p60, SDR, stereo and automatic decoding. Click **Connect**.
6. Confirm video in the OBS canvas and audio in its mixer, then make a short recording. OBS recording settings control the output file separately from these stream settings.
7. Click **Disconnect** to end reception. The plugin does not quit the host app. An app selected for streaming may be launched on the host; this is protocol session control.

Do not open another Moonlight receiver for the same host session during this first test. A host already running a different app is rejected rather than automatically quitting that app.

Changing stream settings (resolution, frame rate, bitrate, codec, host and so on) while connected does not interrupt the stream; click **Connect** again to apply them. Buffering and audio offset apply immediately.

## Roadmap

- **Multiple hosts at once:** the Moonlight streaming core supports one stream per process, so each source will start its own small helper program that runs only the network side and forwards compressed video and audio to OBS over a local socket. Decoding and frame pacing stay in the plugin. Pairing and app launch stay in OBS.
- Windows testing after the Mac builds are proven.

## Receive-only behavior

No keyboard, mouse or controller is advertised or sent. The bundled streaming core is compiled with OBS_RECEIVE_ONLY: input APIs remain uninitialized and its haptics-enable startup message is suppressed. Pairing, launch/resume, transport acknowledgments and stream management still use the host protocol. This is not a passive network sniffer.

## Linux development checks

Install CMake ≥3.28, Ninja, a C++17 compiler, OBS headers, Qt6 Core/Network/Widgets, FFmpeg avcodec/avutil/swscale, Opus, OpenSSL and SIMDe headers. Then run:

```sh
cmake -S . -B build-check -G Ninja -DCMAKE_BUILD_TYPE=Debug
cmake --build build-check --parallel 4
ctest --test-dir build-check --output-on-failure
```

Native headless media tests are currently disabled; the Linux test job checks actual compressed-media decoding. After native builds, test both Mac architectures, Windows, pairing/cancellation, hide/show behavior, reconnect, HDR and audio synchronization against a live host. Hardware acceleration and long recordings need device-level validation.

## License

GPL-3.0-or-later. Upstream licenses are included with the vendored source. Build artifacts distributed to others must retain licenses and corresponding source obligations.
