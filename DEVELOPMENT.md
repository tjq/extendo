# Development Guide

This document provides instructions for building and developing extendo from source.

## Requirements

- macOS 15.5 (Sequoia) or later
- Xcode 14.0 or later

## Building from Source

### Clone the Repository

```bash
git clone https://github.com/tjq/extendo.git
cd extendo
git config core.hooksPath scripts/git-hooks
```

That last line installs the pre-commit hook. `DEVELOPMENT_TEAM` is deliberately
empty in `project.pbxproj`, but Xcode writes your real team ID back into it
whenever it builds with automatic signing; the hook refuses the commit instead of
letting the value land in history. Pass the real value at build time instead:

```bash
export DEVELOPMENT_TEAM="<your 10-char team ID>"
```

### Open in Xcode

```bash
open extendo.xcodeproj
```

### Build and Run

1. Select the **extendo** scheme in Xcode
2. Press **Cmd+R** or select **Product > Run**
3. The app will appear in your menu bar — no permission prompts to grant

### Running Tests

```bash
xcodebuild test -scheme extendoTests -destination 'platform=macOS'
```

Or in Xcode: **Product > Test** (Cmd+U)

## Project Structure

```
extendo/
├── extendo/                    # Main app source
│   ├── extendoApp.swift       # App entry point
│   ├── AppDelegate.swift      # Menu bar setup
│   ├── ClipboardManager.swift # Clipboard monitoring
│   ├── HotkeyManager.swift    # Global hotkey handling
│   ├── SettingsManager.swift  # User preferences
│   ├── LocalizationManager.swift
│   ├── CloudSyncEngine.swift  # CloudKit sync orchestration
│   ├── CryptoVault.swift      # End-to-end encryption for synced items
│   ├── PairingEnvelope.swift  # Device-pairing handshake for sync
│   ├── SyncRecord.swift       # CloudKit record mapping
│   ├── ContentSensitivity.swift
│   ├── Info.plist
│   └── extendo.entitlements
├── extendoTests/              # Unit tests
├── scripts/
│   └── git-hooks/             # pre-commit guard for the project file
└── .github/workflows/         # CI configuration
```

The sync/crypto/model layer (`CloudSyncEngine`, `CryptoVault`, `PairingEnvelope`, `SyncRecord`, `ContentSensitivity`, and friends) is also exposed as a standalone Swift package — see `Package.swift`, which builds those same source files as the `ExtendoCore` library. The Mac app target compiles them directly and doesn't depend on the package; `ExtendoCore` exists so the closed-source iOS companion app can link against the same sync/crypto code.

## Architecture

### ClipboardManager

Monitors the system clipboard using `NSPasteboard.changeCount` polling (every 0.5 seconds). Maintains a history of the last 5 text items with smart deduplication.

### HotkeyManager

Registers global keyboard shortcuts using Carbon's `RegisterEventHotKey`. Unlike a `CGEvent` tap, this doesn't observe the system keystroke stream, so it requires no Accessibility or Input Monitoring permission. Listens for configured key combinations and sets the pasteboard to the matching history item; the user pastes it with the normal Cmd+V.

### AppDelegate

Sets up the menu bar interface and coordinates between managers.

### SettingsManager

Persists user preferences (keyboard shortcut bindings) using UserDefaults.

### Settings search

Every user-visible row in `SettingsView` must be registered in
`SettingsSearchIndex.entries` (id convention `pane.row`) and tagged with
`.settingsSearchAnchor("<same id>")`, or it is invisible to settings search.
`SettingsSearchIndexTests.testCoversKnownSettingsSurface` holds a count
floor — raise it when adding settings.

## Building a Release

This repository is source-only. It builds and tests the app; it does not carry
the packaging, signing, notarization or publishing pipeline that produces the
distributed builds. To make a local Release build:

```bash
xcodebuild -project extendo.xcodeproj \
    -scheme extendo \
    -configuration Release \
    -derivedDataPath build \
    build
```

## Code Signing

### Development

For local development, ad-hoc signing is sufficient:

```bash
codesign --force --deep --sign - "path/to/extendo.app"
```

### Distribution

For distribution, you'll need an Apple Developer account and Developer ID certificate. See [Apple's documentation](https://developer.apple.com/documentation/xcode/notarizing_macos_software_before_distribution) for notarization requirements.

## Technical Notes

- **App Sandbox**: The app is sandboxed (`com.apple.security.app-sandbox` in `extendo.entitlements`) and ships on the Mac App Store, in addition to a Developer ID build distributed via Homebrew.
- **LSUIElement**: The app runs as a menu bar-only app with no dock icon.
- **Clipboard Polling**: macOS doesn't provide clipboard change notifications, so the app polls `NSPasteboard.changeCount` every 0.5 seconds.

## Debugging

Enable Console.app filtering for "extendo" to see any system-level messages. The release build has all debug print statements removed.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution guidelines.
