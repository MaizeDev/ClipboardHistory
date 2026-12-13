# ClipboardHistory

**English** | [简体中文](README-zh.md)

A lightweight, open-source clipboard history app for macOS that keeps all data on your Mac.

> The current minimum requirement is macOS 15.6. The app does not upload clipboard contents or require Accessibility permission.

## Installation

1. Open the project's [Releases page](../../releases/latest).
2. Download the latest `ClipboardHistory-v*.dmg`.
3. Open the DMG and drag `ClipboardHistory` into Applications.
4. Launch the app. Its icon will appear in the menu bar.

This open-source release is ad-hoc signed and is not notarized. macOS may block an app downloaded from the Internet. If that happens, first verify the DMG SHA-256 shown on the Release page. If you trust the official build, the [installation guide](docs/INSTALL-GUIDE.txt) explains how to approve this app through Privacy & Security without disabling Gatekeeper. Do not do this for files from an untrusted source.

## Usage

- Copy text, rich text, images, or files as usual. They are automatically added to your local history.
- Press `⇧⌘C` to show or hide the history panel. You can also pause recording from the menu bar menu.
- Enter a keyword to search content, filenames, or source applications. Searching a long history no longer blocks the UI.
- Click to preview, double-click to copy and close, or drag a record from anywhere in its row. Right-click for copy, pin, favorite and delete actions. The preview button overrides your preference until the panel closes.
- Choose **App** to search source apps by name. Click an icon or press Enter to browse that app’s records. Use Back or Esc to return to the grid.
- **Preferences → 历史面板**: choose automatic, always-on or hidden previews; switch to a horizontal app strip; or turn off glass and entrance animation. The panel follows the system appearance, uses native Liquid Glass on macOS 26+, expands from the notch or fades on other screens, and respects accessibility settings.
- Lists, the App grid, and text/file previews use a thin scrollbar without a track that fades after scrolling. Hover at the right edge to reveal and drag it. Enable **使用系统滚动条** under **Preferences → 历史面板** to follow the macOS scrollbar setting.
- **Preferences → 文件与截图**: hover to see a full image path, copy it, or reveal the original in Finder. If a capture tool supplies only image data, optionally select its save folder. Only new images with a unique recent content match are linked. Folder matching is off by default and source attribution is best-effort.
- Image records remain copyable and draggable after the original disappears. Other files are path-only by default. Optional unencrypted copies cover eligible local files (first 32 entries, 5 MiB total per capture). Missing files without copies are skipped; if none are available, the current clipboard stays intact.
- After deleting an item, use the Undo button or `⌘Z` within 5 seconds to restore it.
- Preferences let you set the history limit, automatic deletion period, and whether clearing history also deletes database backups.
- Very large screenshots are downscaled and re-encoded instead of being dropped silently.

| Key | Action |
| --- | --- |
| `↑` / `↓` | Move the selection |
| `Enter` | Copy the selected item and close the panel |
| `Option + Enter` | Temporarily use the other text copy mode |
| `⌘1`–`⌘9` | Select one of the first nine items |
| `Delete` / `Backspace` | Delete the selected item |
| `⌘P` | Pin or unpin the selected item |
| `⇧⌘F` | Favorite or unfavorite the selected item |
| `⌘Z` | Undo deletion |
| `Esc` | Clear search, return to the App grid if applicable, then close the panel |

Click the menu bar icon and choose **偏好设置…** (Preferences) to view all shortcuts and customize the panel, pin, favorite, and alternative-copy shortcuts. You can also change the default text copy mode, history limit, retention period, launch-at-login behavior, and privacy rules.

## Privacy

- All history data is stored locally with SwiftData.
- The app has no accounts, cloud sync, analytics SDKs, or network upload features.
- Clipboard contents marked confidential, transient, or auto-generated are skipped automatically; content from Apple Passwords and other known password managers is not recorded by default.
- You can clear all history (optionally together with database backups) or ignore specific apps in Preferences.
- Pinned and favorite items are excluded from automatic cleanup, but can still be deleted manually.
- Schema upgrades and database recovery keep up to 5 local backups that may contain old history content; they stay on this Mac.

See [PRIVACY.md](PRIVACY.md) for complete details.

## Building from source

You need macOS and Xcode 26 or later.

1. Open `ClipboardHistory.xcodeproj` in Xcode.
2. Wait for Swift Package Manager to fetch `KeyboardShortcuts` 3.0.1.
3. Select the `ClipboardHistory` scheme and `My Mac`.
4. Click Run.

To build from the command line:

```bash
xcodebuild \
  -project ClipboardHistory.xcodeproj \
  -scheme ClipboardHistory \
  -configuration Debug \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

Run the lightweight logic tests (no Xcode test target required; covers file payloads, search, history management, and undo/restore):

```bash
./scripts/run_logic_tests.sh
```

## Packaging a DMG

DMG creation is handled by the separately installed `dmgkit`; see its README in the dmgkit project. Set the release version, build the Release app, then package it:

```bash
VERSION=1.2.1
xcodebuild -project ClipboardHistory.xcodeproj \
  -scheme ClipboardHistory \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath build/ReleaseDerivedData \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION=5 \
  build
make-dmg build/ReleaseDerivedData/Build/Products/Release/ClipboardHistory.app -v "$VERSION" -o dist
```

`make-dmg` reads the app name and version from its arguments/Info.plist, creates the DMG, and verifies its disk-image checksum. This packaging step does not sign or notarize the app. Ad-hoc builds are suitable only for local testing; public production releases should be signed with a Developer ID certificate and notarized by Apple. See [docs/RELEASING.md](docs/RELEASING.md) and the dmgkit project README.

## License

This project is available under the [MIT License](LICENSE). The `KeyboardShortcuts` dependency is also licensed under the MIT License.
