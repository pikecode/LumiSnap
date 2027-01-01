# LumiSnap · Free, open-source window manager for macOS

**Tile two windows in a 1∶2 split using keyboard shortcuts. Save the entire workspace and restore it with one click.**

[简体中文](README.md) · [Download the latest release](https://github.com/pikecode/LumiSnap/releases/latest) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

LumiSnap is a Mac menu bar app by PikeCode, built with Swift and AppKit. Snap windows to screen edges, create custom grids and restore layouts across displays. It runs locally on Apple Silicon and Intel Macs with macOS 14 or later, with no account or third-party runtime dependencies.

## Save a writing workspace

1. Focus Safari and press `⌃⌥D` to put reference material in the left third. Switch to Notes and press `⌃⌥T` to give your draft the right two thirds.
2. Choose **Workspaces → Capture Current Desktop** from the menu bar. Name it **Writing**. In Settings, remove any unwanted window rules and optionally assign a shortcut.
3. Select **Writing** from the menu bar to arrange available windows. Each rule can also launch its app if needed.

![Writing workspace with Safari in the left third and Notes in the right two thirds](docs/images/workspace-en.png)

Workspaces store app and display assignments and window geometry. Each app manages its own tabs, files and editing position. App size limits can affect the final proportions.

> v1.0.1 improves edge alignment for width-constrained windows and snapping between displays. Simulated layouts passed testing. Physical dual-display testing is still pending. See the [changelog](CHANGELOG.md).

---

## Key Features

- **Drag-to-Edge Snapping & Frosted Glass Preview**: Drag any window toward screen edges, corners, or bottom-edge thirds to preview the snap area in a focusless dark frosted-glass overlay (respects *Reduce Motion*), with hysteresis anti-flicker and instant `ESC` cancel.
- **Fully Customizable Global Shortcuts**: Powered by Carbon `RegisterEventHotKey` for near-zero latency across halves, quarters, thirds, two-thirds, maximize, almost maximize, center, undo snap (restore), and multi-display moves. Supports repeated-press size cycling (`1/2 → 2/3 → 1/3`) and live conflict detection.
- **Custom Snap Layouts & Drag Grid Overlay**: Includes built-in `30/70`, `65/35`, `1:2:1` (`25/50/25`) ultrawide 3-column, and `60/40` focus presets. Create and customize percentage zones visually with independent per-zone global shortcuts, or hold `⌥ Option` while dragging any window to drop directly onto a frosted custom grid.
- **Modifier-Key Arbitrary Move & 9-Zone Resize**: Move any window (including background windows) by holding `⌃⌥` and moving the cursor anywhere inside the window—with seamless edge-snap linkage. Hold `⌃⌥⇧` to resize the nearest edge or corner based on a 3×3 grid. Includes an 8pt dead zone so hotkeys never accidentally nudge windows.
- **One-Click Workspace Layouts**: Capture your current desktop arrangement across all connected displays into an editable workspace preset. Restore any workspace from the menu bar or a global shortcut, with optional auto-launch for closed apps and graceful fallback when external monitors disconnect.
- **Outer Padding, Inner Gaps & App Exclusions**: Fine-tune outer screen padding (`0–24 pt`) and inter-window gaps (`0–24 pt`) with a live preview diagram and an option to ignore outer padding when maximizing. Exclude apps directly from the menu bar or Settings.
- **Multi-Display & Electron Ready**: Engineered for negative-coordinate secondary displays (e.g. dual 4K layouts `-2048..0` + `0..2048`), vertically stacked displays, and mixed-DPI scaling. Includes the `AXEnhancedUserInterface` workaround for Chrome, VS Code, Slack, and Electron apps plus minimum-size overflow clamping.

---

## Installation

### Option 1: Download Universal DMG (Recommended)

Download the matching `.dmg` and `.dmg.sha256` files from [GitHub Releases](https://github.com/pikecode/LumiSnap/releases). The universal build runs on Apple Silicon and Intel Macs with macOS 14 or later. In the download folder, substitute your version in this command.

```bash
shasum -a 256 -c LumiSnap-1.0.1-universal.dmg.sha256
```

1. After you see `OK`, open the DMG, drag `LumiSnap.app` to Applications, and launch it from there.
2. Check the signing status in the release notes. Apple has not notarized ad-hoc builds, so macOS may block the first launch. Only if you trust the source and the checksum matches, follow [Apple’s guidance](https://support.apple.com/en-us/102445) to select **Open Anyway** under **System Settings → Privacy & Security**. Stop if the checksum fails or macOS reports damage or malware.
3. Allow LumiSnap to manage windows in **System Settings → Privacy & Security → Accessibility**. You may need to grant access again after updating an ad-hoc build. Use the menu bar icon to open settings.

### Option 2: Homebrew

The [official tap](https://github.com/pikecode/homebrew-tap) tracks stable releases. Check your installed version first if you already have a newer local build. The same first-launch checks and Accessibility permission apply.

```bash
brew tap pikecode/tap
brew install --cask pikecode/tap/lumisnap
```

### Option 3: Build from Source

Requires macOS 14+ and Xcode 15.3+ (Swift 5.10+):

```bash
git clone https://github.com/pikecode/LumiSnap.git
cd LumiSnap
swift test
./scripts/bundle.sh --install          # Native release build + install to /Applications
./scripts/bundle.sh --universal --dmg  # Universal Binary + DMG + SHA-256
```

### Drag snapping and macOS window tiling

Pause for about 150 ms at a shared display edge to preview and snap. Outer edges still respond immediately.

On macOS 15 or later, use the menu bar to check system tiling if you see two previews or a window jumps. LumiSnap reads the relevant preferences and flags unknown settings for manual review. Turn off overlapping gestures in System Settings → Desktop & Dock → Windows, or pause LumiSnap drag snapping and the drag grid while keeping shortcuts.

---

## Default Shortcuts

All shortcuts can be customized, cleared, or reset in **Settings → Shortcuts**:

| Category | Action | Default |
| :--- | :--- | :--- |
| **Halves** | Left / Right / Top / Bottom Half | `⌃⌥←` / `⌃⌥→` / `⌃⌥↑` / `⌃⌥↓` |
| **Quarters** | Top Left / Top Right / Bottom Left / Bottom Right | `⌃⌥U` / `⌃⌥I` / `⌃⌥J` / `⌃⌥K` |
| **Thirds** | First / Center / Last Third | `⌃⌥D` / `⌃⌥F` / `⌃⌥G` |
| **Two-Thirds** | First Two Thirds / Last Two Thirds | `⌃⌥E` / `⌃⌥T` |
| **Common** | Maximize / Almost Maximize / Center / Restore | `⌃⌥↩` / `⌃⌥⇧↩` / `⌃⌥C` / `⌃⌥⌫` |
| **Multi-Display** | Next Display / Previous Display | `⌃⌥⌘→` / `⌃⌥⌘←` |
| **Drag Grid** | Reveal Custom Layout Grid while dragging | Hold `⌥ Option` while dragging |
| **Modifier Drag** | Move Window / 9-Zone Resize Window | Hold `⌃⌥` / `⌃⌥⇧` + move cursor |

---

## Privacy

- **Local processing** — Window titles may be read as fallback identifiers. Window information stays on your Mac. There is no telemetry or cloud sync.
- **Minimal Permissions**: Only requests macOS Accessibility access to inspect and adjust window bounds. Network access occurs solely when you explicitly click *Check for Updates* (GitHub Releases API over HTTPS).

## License

Released under the [MIT License](LICENSE).

## More Mac utilities by PikeCode

- [LumiShot](https://github.com/pikecode/LumiShot) · Screen capture, annotation, OCR and recording
- [LumiBar](https://github.com/pikecode/LumiBar) · Menu bar organization and search
- [LumiRest](https://github.com/pikecode/LumiRest) · Break timers and reminders
