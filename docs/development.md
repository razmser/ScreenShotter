# Development

Guide to building, testing, signing, and releasing ScreenShotter from source.

## Prerequisites

- macOS 14+ (macOS 15+ to test screen recording)
- Xcode / Swift 6.2 toolchain
- [`just`](https://github.com/casey/just) (optional — all recipes wrap `swift` and scripts in `scripts/`)

## Build, run, and install

```sh
just app       # build build/ScreenShotter.app (release config)
just run       # build and launch build/ScreenShotter.app
just install   # build, copy to /Applications/ScreenShotter.app, and launch
just test      # run the test suite (extra args pass through to `swift test`)
just icon      # regenerate Resources/AppIcon.png from CaptureGlyph.swift
just clean     # remove .build and build
```

Without `just`, invoke the underlying commands directly:

```sh
./scripts/build-app.sh   # build build/ScreenShotter.app
swift test               # run tests
```

### Build environment variables

`scripts/build-app.sh` accepts optional environment variables:

| Variable | Default | Purpose |
| --- | --- | --- |
| `CONFIG` | `release` | Swift build configuration (`debug` or `release`) |
| `SIGN_IDENTITY` | First `Apple Development` cert, else `-` | Signing identity passed to `codesign` |
| `VERSION` | Value in `Resources/Info.plist` | Overrides `CFBundleShortVersionString` |
| `BUILD_NUMBER` | Value in `Resources/Info.plist` | Overrides `CFBundleVersion` |

Example debug build with ad-hoc signing:

```sh
CONFIG=debug SIGN_IDENTITY=- ./scripts/build-app.sh
```

## Testing

```sh
just test
just test --filter Crop
```

The test target (`Tests/ScreenshotterTests`) covers:

- Image rendering, export formats (WebP, PNG, JPEG), Retina DPI metadata, OCR/QR recognition, and margin trimming (`ImageWorkflowTests.swift`)
- Canvas annotations, hit-testing, moving, resizing, and styling (`AnnotationEditingTests.swift`)
- Undo/redo change tracking and hotkey conflict detection/retry (`EditorChangeTrackingTests.swift`)
- Editor window lifecycle (`EditorLifecycleTests.swift`)
- Screen Recording permission request at launch, error handling, and `tccutil` reset flow (`ScreenRecordingPermissionTests.swift`)

> [!NOTE]
> The OCR/QR tests use macOS Vision and Core Image services. Run them from a normal local terminal rather than a restricted shell sandbox.

## Code signing & Screen Recording permissions

macOS ties the **Screen & System Audio Recording** permission to the app bundle's code signature:

- **Default local builds**: `scripts/build-app.sh` automatically selects the first `Apple Development` certificate in your keychain (by SHA-1 hash, with `--timestamp=none` so builds work offline). Because the designated requirement stays stable, your Screen Recording permission survives rebuilds.
- **Ad-hoc builds**: If no `Apple Development` identity is found—or if you set `SIGN_IDENTITY=-`—the app is ad-hoc signed. Every rebuild produces a new CDHash, so each rebuild asks for Screen Recording permission again at launch until you reset and re-grant it.

If ScreenShotter keeps asking for the permission after switching between signed, ad-hoc, or release builds even though it looks enabled in System Settings, click **Reset Permission…** in its permission request (see [Troubleshooting](../README.md#troubleshooting)). The request offers that only to an app with ScreenShotter's bundle identifier, the one whose permission the reset clears—not to a copy with another identifier or to the bare executable.

## Notarization & releases

### Manual notarization

Build with a **Developer ID Application** certificate, then run `scripts/notarize.sh` to submit to Apple's notary service, staple the ticket, and verify with `spctl`:

```sh
SIGN_IDENTITY="Developer ID Application" ./scripts/build-app.sh
NOTARY_PROFILE="your-keychain-profile" ./scripts/notarize.sh
```

Credentials can be supplied in either of two ways:

- `NOTARY_PROFILE`: A keychain profile saved via `xcrun notarytool store-credentials`.
- `NOTARY_KEY`, `NOTARY_KEY_ID`, and (for team keys) `NOTARY_ISSUER`: App Store Connect API `.p8` key path, key ID, and optional issuer ID.

### Automated releases

Pushing a version tag matching `v*.*.*` triggers [`.github/workflows/release.yml`](../.github/workflows/release.yml), which:

1. Runs `swift test`.
2. Builds, signs (`Developer ID Application`), and notarizes `ScreenShotter.app`.
3. Packages `ScreenShotter-<version>.zip` and its `.sha256` checksum.
4. Generates conventional-commit release notes via `scripts/release-notes.sh` and creates a GitHub Release.
5. Updates `Casks/screenshotter.rb` in `razmser/homebrew-tap`.

## Project structure

```text
Sources/Screenshotter/
├── main.swift                      # Entry point & helper modes (--compile-text-model, --check-screen-recording-permission)
├── AppDelegate.swift               # Menu bar item, Dock presence, capture orchestration
├── ScreenCapture.swift             # ScreenCaptureKit display & window capture
├── AreaSelection.swift             # Frozen multi-display selection overlay & ⌥-trim
├── ScreenRecorder.swift            # ScreenCaptureKit MP4 recording (macOS 15+)
├── TextRecognition.swift           # QR detection, Vision OCR, background model pre-warming
├── Output.swift                    # Clipboard export, file saving, Spotlight capture tag
├── WebP.swift                      # Lossless WebP encoding with ICC profile & EXIF DPI
├── PixelBuffer.swift               # RGBA pixel buffer & uniform-margin detection
├── Settings.swift                  # UserDefaults-backed preferences & defaults
├── SettingsView.swift              # SwiftUI Settings window & shortcut recorder
├── HotKeyManager.swift             # Carbon global hotkeys & conflict detection
├── Shortcut.swift                  # Key code / modifier representation & display formatting
├── SystemShortcut.swift            # macOS symbolic hotkey lookup & disabling
├── SystemSettingsNames.swift       # Localized names for macOS shortcuts
├── ScreenRecordingPermission.swift # Permission request at launch, restart once granted, error alerts & scoped tccutil reset
├── PermissionRequestView.swift     # SwiftUI permission request shown until access is granted
├── CaptureGlyph.swift              # Vector capture glyph & selection cursor
├── StatusIcon.swift                # Menu bar icon & conflict badge
├── Toast.swift                     # Floating HUD status notifications
└── Editor/
    ├── EditorWindowController.swift # Editor window, toolbar, zoom, export & close alerts
    ├── CanvasView.swift             # Interactive drawing, selection, text editing, shortcuts
    ├── CanvasDocument.swift         # Undo/redo history, crop state, full-res rendering
    ├── Annotation.swift             # Tool definitions, mark rendering, pixelation
    ├── AnnotationGeometry.swift     # Bounds, resize handles, hit-testing, transforms
    └── MarkerStroke.swift           # Highlighter nib path & cursor

Tests/ScreenshotterTests/           # Regression & unit test suite
Resources/                          # Info.plist and AppIcon.png
scripts/                            # Build, notarization, icon, and release-note scripts
```

## Diagnostics

Text recognition model compilations and errors are logged to macOS unified logging:

```sh
log show --last 1h --predicate 'subsystem == "com.razmser.screenshotter"'
```
