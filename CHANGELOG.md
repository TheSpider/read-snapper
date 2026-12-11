# Changelog

All notable changes to ReadSnapper are listed here. Newest first.
The format follows [Keep a Changelog](https://keepachangelog.com/), and versions follow [Semantic Versioning](https://semver.org/).

## [0.1.0] - 2026-12-10

First release.

### Added
- Global capture hotkey (default ⇧⌘2), changeable in Settings. It works without Accessibility permission.
- Region selection on a frozen snapshot of the screen. It shows the size in pixels, supports multiple displays, Shift constrains to a square, and Esc or right-click cancels.
- Editor window with Rectangle and Pencil tools, 6 colors, 3 line widths, and undo/redo.
- Select, move, resize, nudge, restyle and delete rectangles and pencil strokes after drawing them.
- Adjust Region: grow, shrink or move the captured region after the snap. Annotations stay in place and the change can be undone.
- Copy to the clipboard (⌘C or Return) and save as PNG (⌘S).
- Settings: capture shortcut, default color and width, close after copying, save folder, launch at login, and Quit.
- Opening ReadSnapper again while it's running shows Settings, for when the menu-bar icon is hidden behind the notch.
- The menu-bar menu shows the current capture shortcut.
- Universal build (Apple Silicon + Intel), signed with Developer ID and notarized by Apple.

[0.1.0]: https://github.com/TheSpider/read-snapper/releases/tag/v0.1.0
