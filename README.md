<p align="center">
  <img src="docs/assets/extendo-spin.gif" width="200" alt="extendo logo — spinning 3D e" />
</p>

# extendo

[![CI](https://github.com/tjq/extendo/actions/workflows/ci.yml/badge.svg)](https://github.com/tjq/extendo/actions/workflows/ci.yml)
[![Mac App Store](https://img.shields.io/badge/Mac%20App%20Store-extendo-0D96F6?logo=apple&logoColor=white)](https://apps.apple.com/us/app/extendo/id6758673664?platform=mac)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![macOS](https://img.shields.io/badge/macOS-15.5%2B-brightgreen)](https://www.apple.com/macos/)

A lightweight macOS menu bar app that extends your clipboard with history, global keyboard
shortcuts for quick pasting, and optional end-to-end encrypted iCloud sync across your devices.

Website: <https://extendo.poob.me>

## Features

- **Clipboard History** - Automatically tracks copied text and images (history size configurable, up to 1000 items)
- **Global Hotkeys** - Paste any of your last 10 copies with ⌘⌥1–0, customizable
- **iCloud Sync** - Optional end-to-end encrypted sync of your clipboard across your devices
- **Menu Bar Access** - Click the menu bar icon to view and manage clipboard history
- **Smart Deduplication** - Moves existing items to the top instead of creating duplicates
- **Privacy Focused** - No servers, no analytics; sync (if enabled) goes only through your private iCloud, end-to-end encrypted
- **Lightweight** - Runs quietly in the background with minimal resource usage

## Installation

### Homebrew

```sh
brew install tjq/tap/extendo
```

Builds distributed this way are Developer ID-signed and notarized by Apple. Update later
with `brew upgrade extendo`.

### Mac App Store

[extendo on the Mac App Store](https://apps.apple.com/us/app/extendo/id6758673664?platform=mac)

### Building from Source

See [DEVELOPMENT.md](DEVELOPMENT.md) for build instructions.

This repository holds the app source. The packaging, signing and notarization pipeline
that produces the released builds lives outside it, so the Homebrew and Mac App Store
downloads above can't be reproduced from a clone — but the app itself builds and runs.

Builds made without an Apple Developer team have no iCloud entitlement, so they run with
cloud sync disabled. Everything else — history, hotkeys, the popup — works normally.

## Usage

### Keyboard Shortcuts

The default keyboard shortcuts use **Cmd+Option** as the modifier:

| Shortcut | Action |
|----------|--------|
| Cmd+Option+1 | Paste most recent item |
| Cmd+Option+2 | Paste 2nd most recent item |
| … | … |
| Cmd+Option+9 | Paste 9th most recent item |
| Cmd+Option+0 | Paste 10th most recent item |

Shortcuts can be customized in the Settings window (Cmd+,).

### Menu Bar

Click the **e** icon in your menu bar to:
- View your clipboard history
- Paste or remove individual items
- Clear all history
- Access settings
- Quit the app

## Permissions

extendo doesn't require any special permissions — there's nothing to grant in System Settings.

Global hotkeys are registered with Carbon's `RegisterEventHotKey`, which asks the WindowServer to deliver a targeted event when the combo is pressed. It doesn't observe the system keystroke stream, so it needs no Accessibility or Input Monitoring access. Pasting works the same way: picking a history item just writes it to the system pasteboard (`NSPasteboard`) — extendo never simulates a keystroke, so you paste it yourself with the normal Cmd+V.

### What Data Does extendo Access?

- **Clipboard content** - Text and images you copy are stored locally on your machine
- **Keyboard events** - Only listens for the configured hotkey combinations
- **Network** - Used only for optional iCloud sync, which is end-to-end encrypted; there are no third-party servers, analytics, or trackers

## Requirements

- macOS 15.5 (Sequoia) or later
- Apple Silicon or Intel Mac

## Troubleshooting

### Hotkeys not working

1. Check whether another app has already claimed the same Cmd+Option combination
2. Try a different shortcut in the Settings window (Cmd+,)
3. Restart the app

### App not appearing in menu bar

- Look for the **e** icon on the right side of the menu bar
- Some icons may be hidden - look for the `>` arrow to reveal hidden items

### Paste not working in some apps

extendo doesn't simulate keystrokes — a hotkey just sets the system pasteboard to the chosen item. If nothing appears after pressing the shortcut:
- The clipboard content is still set correctly; paste it manually with Cmd+V
- Make sure a text field in the target app is focused before pasting

## License

[MIT License](LICENSE) - Feel free to modify and distribute.

## Contributing

Contributions are welcome! Please see [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines.
