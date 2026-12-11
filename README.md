# ReadSnapper

A tiny, fast screenshot tool for macOS. It covers the few things
you actually use from big screenshot suites, and nothing else:

- **Global hotkey** (default **⇧⌘2**) to capture a region.
- **Drag** a region on a frozen screenshot. Shift makes it a square, Esc cancels.
- **Fix the region afterwards** if you let go too early. The whole screen is kept, so you can grow it as well as shrink it.
- **Annotate** in a small editor with **rectangles** or a **pencil**, using 6 colors and 3 line widths, with undo and redo.
- **Copy** to the clipboard or **save** a PNG.

Native Swift/AppKit with ScreenCaptureKit and no third-party dependencies.
It lives in the menu bar and uses no CPU when idle.

## Install

1. Download **ReadSnapper-x.y.z.dmg** from the [latest release](https://github.com/TheSpider/read-snapper/releases/latest).
2. Open it and drag **ReadSnapper** onto **Applications**.
3. Launch ReadSnapper. A viewfinder icon appears in the menu bar at the top right of the screen.
4. Press **⇧⌘2**. The first time, macOS asks for **Screen Recording** permission. Enable
   ReadSnapper in *System Settings → Privacy & Security → Screen & System Audio Recording*,
   then quit and reopen it.

ReadSnapper runs on macOS 14+ on both Apple Silicon and Intel Macs. It is signed with a
Developer ID and notarized by Apple, so it opens without security warnings.

To launch it at login, turn on **Launch at login** in Settings.

## Build from source

Requires macOS 14+ and Xcode (or the Command Line Tools).

```sh
git clone https://github.com/TheSpider/read-snapper.git && cd read-snapper
make cert      # one time: creates a local "ReadSnapper Dev" signing cert
make install   # builds, signs, copies to /Applications, launches
```

`make cert` matters because macOS ties the Screen Recording permission to the
app's signature. With a stable local certificate you grant the permission once,
and it survives rebuilds. Without it, `make` falls back to ad-hoc signing, and
you'd have to re-grant the permission after every build.

## Using it

| Where | Key | Action |
|---|---|---|
| Anywhere | ⇧⌘2 (configurable) | Capture region |
| Selecting | drag / Shift-drag | Select region / square |
| Selecting | Esc or right-click | Cancel |
| Editor | R / P | Rectangle / Pencil tool |
| Editor | 1–6 | Red, Yellow, Green, Blue, Black, White |
| Editor | [ / ] | Thinner / thicker line |
| Editor | Shift-drag | Square rectangle |
| Editor | click a rectangle's border or a pencil line | Select it (any tool) |
| Editor | drag the mark / a handle | Move it / resize a rectangle (Shift on a corner = square) |
| Editor | ← → ↑ ↓ (Shift = 10pt) | Nudge the selection |
| Editor | color / width / 1–6 / [ ] | Restyle the selection |
| Editor | Delete | Delete the selection |
| Editor | Esc | Deselect (press again to close) |
| Editor | C or the crop button | Adjust Region: show the whole frozen screen and drag the region's edges, handles or body, or draw a new region |
| Adjusting | Return / double-click / C | Apply the new region (undo with ⌘Z) |
| Adjusting | Esc | Cancel the adjustment |
| Editor | ⌘Z / ⇧⌘Z | Undo / Redo |
| Editor | ⌘C or Return | Copy to clipboard (closes the editor by default) |
| Editor | ⌘S | Save PNG (default `~/Pictures/ReadSnapper`) |
| Editor | Esc / ⌘W | Close |

Settings are in the menu-bar icon → **Settings…**. You can also **open ReadSnapper again** (Spotlight, Finder) while it's running, which helps if the icon is hidden behind a MacBook notch:
- capture shortcut
- default color and width
- whether copying closes the editor
- save folder
- launch at login

## Releasing a notarized DMG

Requires an Apple Developer Program membership. One-time setup:

1. **Developer ID certificate.** In Xcode, go to Settings → Accounts → your team → Manage Certificates → **+** → *Developer ID Application*. This needs the Account Holder role, or Admin with certificate access.
2. **Notarization credentials.** Create an app-specific password at account.apple.com (Sign-In and Security → App-Specific Passwords), then run:
   ```sh
   xcrun notarytool store-credentials ReadSnapper --apple-id <your Apple ID> --team-id <TEAMID>
   ```
   This saves the credentials in your keychain under the profile name `ReadSnapper`.

Then, for each release (bump `CFBundleShortVersionString` in `Resources/Info.plist` first):

```sh
make notarize   # universal build → Developer ID sign (hardened runtime) → DMG → notarize → staple
```

Then add the version to `CHANGELOG.md`, commit, and publish it:

```sh
make publish    # tags vX.Y.Z, pushes the tag, creates a GitHub Release with the DMG and changelog notes
```

The result is `build/ReadSnapper-<version>.dmg`. It opens on any Mac (Apple Silicon or Intel, macOS 14+) without Gatekeeper warnings.

## Project layout

```
Sources/ReadSnapper/
  AppDelegate.swift          menu-bar item, main menu (key equivalents), editor lifecycle
  Hotkey.swift               Carbon global hotkey + Shortcut model
  Prefs.swift                palette, widths, UserDefaults settings
  Capture/                   ScreenCaptureKit grab, selection overlay, permission flow
  Editor/                    canvas, annotations, renderer, editor window
  Output/                    clipboard + PNG saving
  Settings/                  SwiftUI settings + shortcut recorder
scripts/                     dev cert + icon generator
```

## License

MIT. Do whatever you like with it.
