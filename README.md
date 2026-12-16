<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="ScreenShotter icon">
</p>

<h1 align="center">ScreenShotter</h1>

<p align="center">
  A lightweight, native macOS screenshot, annotation, OCR/QR, and screen recording tool.<br>
  <strong>Shortcut → optional editor → clipboard or folder.</strong>
</p>

<p align="center">
  <img src="docs/screenshotter.png" alt="ScreenShotter editor toolbar and Settings window">
</p>

**Requirements:** macOS 14+ on Apple silicon (macOS 15+ for screen recording). Tested primarily on macOS 26.5.2.

## Install

Using Homebrew:

```sh
brew install --cask razmser/tap/screenshotter
```

Or download the latest archive from [Releases](https://github.com/razmser/ScreenShotter/releases) and move `ScreenShotter.app` to `/Applications`.

## First-time setup

1. **Grant Screen Recording permission**
   Every capture mode requires **Screen & System Audio Recording** permission—not just video recording—so ScreenShotter asks for it at launch and starts only once it has it. Click **Allow** (or **Quit** to leave), then enable ScreenShotter in **System Settings → Privacy & Security → Screen & System Audio Recording**. ScreenShotter opens as soon as it's allowed, so if macOS offers **Quit & Reopen**, you can pick either answer; if ScreenShotter doesn't come back after that, open it again. If ScreenShotter isn't listed there, quit System Settings and try again, or add it with **+**. (Accessibility permission is not required.)
2. **Resolve shortcut conflicts**
   The defaults `⇧⌘3`, `⇧⌘4`, and `⇧⌘5` intentionally match macOS's built-in screenshot shortcuts. While macOS's shortcuts are enabled, ScreenShotter badges its menu bar icon and flags each conflict in **Settings → Shortcuts**. Click **Unassign system** next to a conflicting shortcut to disable macOS's copy, record a different shortcut of your own, or disable them manually in **System Settings → Keyboard → Keyboard Shortcuts → Screenshots**.

## Capturing

Trigger captures via global shortcuts or from the menu bar icon:

| Action | Default shortcut | What it does |
| --- | --- | --- |
| **Capture screen** | `⇧⌘3` | Captures the display currently under the mouse pointer |
| **Capture area** | `⇧⌘4` | Captures a region, display, or single window |
| **Record screen** *(macOS 15+)* | `⇧⌘5` | Records a region, display, or single window to MP4; press again to stop |
| **Capture text/QR** | `⇧⌘7` | Extracts QR code contents or text (on-device OCR) and copies it to the clipboard |

### Selecting an area, display, or window

Applies to **Capture area** (`⇧⌘4`), **Capture text/QR** (`⇧⌘7`), and **Record screen** (`⇧⌘5`):

- **Drag** to select a region (dimensions are shown in pixels).
- **Click** without dragging to pick the entire display.
- **Double-click** to capture or record the window under the cursor on its own, even if other windows cover it.
- **Hold `⌥` when releasing a drag** to automatically trim uniform margins (for example, solid window chrome or flat background around a dialog).
- **Press `Esc` or right-click** to cancel.

### Text & QR capture (`⇧⌘7`)

Select any region, display, or window: if one or more QR codes are present, their decoded values are copied; otherwise ScreenShotter runs on-device Apple Vision OCR with automatic language detection and copies the recognized text.

### Screen recording (`⇧⌘5`, macOS 15+)

Records H.264 video at up to 60 fps straight to an MP4 file in your screenshots folder, with optional click highlights (**Show clicks** in Settings).

- **Stop recording:** press `⇧⌘5` again, click `⏹` in the menu bar (shown automatically while recording even if the menu bar icon is hidden), or use macOS's system screen-sharing indicator.
- **After stopping:** follows your **After capture** setting—**Open editor** opens the MP4 in its default app (QuickTime Player by default, ready to trim), while **Copy to clipboard** and **Copy and save** also place the saved MP4 file on the clipboard.

## Editor

By default, screenshots open in the built-in editor. Multiple editor windows can be open at once.

### Tools & shortcuts

Single-key shortcuts switch tools whenever you aren't typing text:

| Key | Tool | Notes |
| --- | --- | --- |
| `V` | **Select** | Move or resize marks; double-click text to edit; toolbar restyles the selection; `⌫` deletes |
| `A` | **Arrow** | Hold `⇧` to snap to 45° angles |
| `R` | **Rectangle** | Hold `⇧` for a square |
| `O` | **Ellipse** | Hold `⇧` for a circle |
| `P` | **Pen** | Freehand stroke |
| `H` | **Highlight** | Translucent marker with its own color (yellow by default) and width |
| `T` | **Text** | Click to place; sizes `18` / `26` / `42`; `Esc` or click outside commits |
| `B` | **Pixelate** | Drag to obscure a region; hold `⇧` for a square; moving/resizing re-pixelates |
| `C` | **Crop** | Drag to crop; hold `⇧` for a square; fully undoable |

### Export & canvas shortcuts

- `↩` (Return) / **Done** — runs your configured **Editor “Done”** action (default: copy to clipboard) and closes the window
- `⌘C` / **Copy** — copies the rendered image to the clipboard without closing
- `⌘S` / **Save** — saves to your screenshots folder without closing
- `⇧⌘S` — **Save As…** to choose a folder and filename
- `⌘Z` / `⇧⌘Z` — undo / redo (annotations, transforms, and crops)
- **Pinch** on trackpad — zoom canvas (10%–800%)
- `Esc` — deselects the current mark, or closes the editor
- `⌘W` — closes the editor (asks before discarding unexported edits unless turned off in Settings)
- `⌘,` — opens **Settings**

## Settings & output

Open **Settings…** from the menu bar icon, or press `⌘,` in an editor window:

- **Shortcuts:** Click any shortcut to record a new combo (`⌘`, `⌥`, or `⌃` plus a key, or any function key `F1`–`F20`), click `×` to clear it, or click **Unassign system** to resolve a macOS conflict.
- **Workflow:** Choose what happens **After capture** (*Open editor*, *Copy to clipboard*, *Save to folder*, *Copy and save*), what **Editor “Done”** does, and whether to confirm before closing an unexported editor.
- **Saving:** Screenshots save to `~/Documents/ScreenShots` by default as lossless **WebP** (default), **PNG**, or **JPEG**. Saved files preserve color profiles and Retina DPI, use timestamped non-clashing filenames, and are tagged for Spotlight as macOS screenshots. Clipboard copies include PNG and TIFF at logical Retina size.
- **Menu bar & Dock:** ScreenShotter lives in the menu bar and only appears in the Dock while an editor window is open. You can enable **Launch at login** (starts quietly without opening Settings) or turn off **Show in menu bar** (reopen ScreenShotter or press `⌘,` in an editor to return to Settings).

## Troubleshooting

### Screen Recording permission fails after updating or switching builds

macOS binds Screen Recording permission to the app's code signature. Switching to a differently signed or ad-hoc build can leave ScreenShotter toggled on in System Settings while it keeps asking for the permission at launch, and toggling it off and on often does not clear the stale entry.

1. Launch ScreenShotter and click **Allow**. In System Settings, ScreenShotter is already on.
2. Quit System Settings, or open ScreenShotter again, to bring its permission request back, and click **Reset Permission…** in it. This clears *only* ScreenShotter's Screen Recording entry—other apps are untouched.
3. Click **Allow** again and enable ScreenShotter in System Settings. If it isn't listed, quit System Settings and try again, or click **+** and select the app at the path shown in the request.

If a capture fails for lack of permission while ScreenShotter is running, its error dialog offers the same **Reset Permission…**.

If resetting fails, open **System Settings → Privacy & Security → Screen & System Audio Recording**, remove ScreenShotter with **−**, add it back with **+**, enable it, and relaunch.

### First text/QR capture takes a moment

macOS compiles Vision's on-device OCR model into the app's caches folder on first use (roughly 30 seconds) and may purge it later to reclaim space. ScreenShotter pre-warms the model in the background at launch and after cache purges; if you run an OCR capture before compilation finishes, a notification lets you know it's preparing.

## Build from source

Requires macOS 14+ and a Swift 6.2 toolchain (Xcode). With [`just`](https://github.com/casey/just):

```sh
just run       # build build/ScreenShotter.app and launch it
just install   # copy to /Applications and launch
just test      # run image, export, OCR/QR, editor, and permission tests
```

See [docs/development.md](docs/development.md) for direct `swift` / script commands, code signing details, notarization, releases, and project layout.

## License

[MIT](LICENSE)
