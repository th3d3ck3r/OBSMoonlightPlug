# Changelog

## Build on a Mac without Xcode

- New `macos-clt` preset: builds with only Apple's Command Line Tools for the Mac's chip, against the libobs in an installed OBS.app and OBS's headers from the pinned source. The Xcode `macos` preset is unchanged.
- `scripts/macos-load-test.sh` loads a built plugin into a real OBS libobs and checks its source registers. A new CI job switches Xcode off, builds against the official OBS 31.1.1 Apple Silicon download and runs this load test.
- `scripts/build-mac.sh` uses the Command Line Tools mode when OBS is installed. `bundle-runtimes.py` takes `--archs`.

## Pairing, frame pacing and connection repair

- Moonlight-style pairing: random PIN per attempt shown in a pop-up, Cancel support, Unpair button. Pairings are stored per host ID (migrated from the old per-address files).
- Frame pacing: frames are released on the local clock at a steady offset from the host's capture timestamps, and the source runs in OBS unbuffered mode, fixing stutter at 60 FPS streams on a 60 FPS canvas. Audio resyncs in both directions.
- Editing Source Properties no longer restarts a running stream; buffering and audio offset apply live. Fixed a missed stream-ended wakeup and reset the reconnect backoff after a long stream.
- scripts/build-mac.sh: checked one-command build and install on a Mac.

## Hardware video color repair

Pass decoded NV12/P010 frames directly to OBS with their original plane pitches instead of running a redundant same-format swscale conversion. The full-range NV12 conversion could leave chroma zeroed, causing green video. Regression tests check chroma values across padded rows for SDR/HDR and full/limited range.

## Self-contained HTTPS

Use bundled OpenSSL for client identities, exact host certificate pins and HTTPS, with ordinary Qt TCP/DNS sockets. The receiver no longer needs OBS to provide Qt TLS plugins. Adds real mutual TLS, wrong-pin rejection, framing, timeout and cancellation integration tests with Qt plugin discovery disabled.

## Mac packaging repair

Write the runtime inventory before signing, sign nested libraries before sealing the plugin, and verify the signature both before archiving and after extracting the final download ZIP. Repairs the invalid sealed resource in preview.10. Builds remain ad-hoc signed and are not Apple-notarized.

## 0.1.0 preview

Initial receive-only OBS source, Moonlight 6.2 transport, stream controls, FFmpeg/Opus decoding and Windows/Mac build workflows. Native and live-host testing pending.
