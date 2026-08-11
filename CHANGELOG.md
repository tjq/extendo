# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.4.0] - 2026-08-11

### Added

- **Settings search.** A fuzzy search field above the Settings sidebar jumps
  straight to a matching row — scrolling it into view and flashing it — so a
  buried toggle no longer means hunting through every section by hand.
- **Launch at login** toggle in Settings, backed by `SMAppService`.
- **History retention controls.** Settings > History adds age-based
  retention (items older than the chosen window prune automatically), a
  "clear on quit" toggle, and a manual Clear History button.
- **Capture toggles.** Images, files, and rich text can each be excluded
  from capture independently, alongside a max item size so oversized pastes
  are skipped rather than silently filling up history.
- **Menu bar icon styles**, plus a "hide icon" mode with a reopen escape
  hatch (a shortcut still summons the popup when the icon itself is gone).
- **Auto-paste on selection**, gated behind the Accessibility permission —
  picking an item pastes it directly instead of only copying it. Pairs with
  a **paste-as-plain-text default**; holding ⌥ while pasting inverts
  whichever mode is set.
- **Auto-expire sensitive items**, independent of normal history retention,
  plus a **never-capture** toggle that skips recording sensitive content
  (API keys, card numbers, etc.) in the first place.
- **Regex ignore rules.** Clipboard content matching a user-defined pattern
  is never captured — for secrets a copy pattern alone can't catch, like an
  internal token format.
- **Paste transformations.** Optional trim-whitespace and strip-tracking-
  params-from-URLs cleanup, applied on paste rather than on capture, so
  history keeps the original content.
- **Fuzzy matching** as an option for the popup's own item search, for
  matches that aren't a strict substring.
- **Global hotkey to paste the latest item as plain text** — a second
  hotkey alongside the popup shortcut and the ⌘⌥-digit quick-paste slots,
  with the same collision guard against reusing a claimed chord.
- **Close popup after paste** toggle — turn it off to keep the popup open
  and paste several items in a row instead of it dismissing after each one.
- **Popup target-display setting**, choosing which screen the
  hotkey-summoned popup opens on (the screen with the mouse pointer, the
  screen with the active window, or a specific display) alongside the
  existing corner-position setting.
- **Preview line count.** Settings > Appearance can set the popup row's
  title to wrap 1–3 lines instead of always truncating to one, for previewing
  more of a long item at a glance.
- **Timestamp toggle**, showing (or hiding) each row's relative copy time
  in the popup's meta line.
- **Keyboard-hint toggle**, hiding the footer's shortcut chips for a
  cleaner popup once they're memorized.
- **Play sound on copy** toggle — a short system sound plays when a
  genuinely new clipboard item lands (not when a repeat copy just refreshes
  an existing item to the top).
- **Language override.** Settings can pin the app's UI language instead of
  following the system locale; unsupported languages fall back to English
  per string.
- **Settings import/export**, serializing every user-facing preference to
  a human-readable JSON file and back, for backing up or moving settings to
  another Mac.
- **Update check for non-App Store builds**, asking GitHub for the latest
  release at most once a day. Default **off** — this is the app's only
  non-iCloud network call — with a manual "Check Now" button in Settings.

## [1.3.0] - 2026-08-08 (macOS build 9)

### Added

- **Full-height popup.** The ⌘⌥V popup's item list now grows to fill the
  screen's visible height instead of capping at 360pt, so a whole page of
  history shows without scrolling. The list only scrolls again when a large
  "items per page" setting meets a short screen.
- **Popup position setting.** Settings > Appearance can now pin the
  hotkey-summoned popup to a screen corner (top/bottom × left/right) instead
  of opening at the mouse pointer. The menu-bar popup still drops down from
  its icon.
- **Text and icon size settings.** Settings > Appearance adds sliders for the
  popup's item text size (10–16pt) and the leading source-app icon size
  (14–32pt), mirrored live in the appearance preview.

## [1.2.1] - 2026-07-29 (macOS build 8)

### Added

- **"Show app icons" toggle** in Settings > Appearance. Turning it off drops
  the leading source-app icon from every popup row for a more compact list.

### Fixed

- **`ExtendoCore` builds for iOS again.** `CloudSyncEngine.isCloudKitEntitled`
  called `SecTaskCreateFromSelf` / `SecTaskCopyValueForEntitlement`, which are
  macOS-only — `SecTask.h` ships in no iOS SDK — so the package failed to
  compile for iOS at all, breaking the companion app's build. The check is now
  `#if os(macOS)`-guarded. Regression from 1.2.0.
- **The ⌘⌥V popup no longer clips its own contents.** The footer hint row
  (keyboard hints + item count + pager) could exceed the popup's fixed 440pt
  width; SwiftUI centres oversized content inside a fixed frame, so the clip
  shape sliced both edges — cutting the row icons off the left and the pager
  off the right. The footer now sheds hints until it fits. This showed up
  "sometimes" because it took more than one page of history to push the row
  over the limit.

## [1.2.0] - 2026-07-25 (macOS build 7)

### Added

- **Popup themes.** A set of theme presets for the ⌘⌥V popup, selectable
  from the expanded Appearance section in Settings.
- **Custom colors.** A colour picker for building your own popup palette
  when none of the presets fit.
- **Pagination** in the popup, so long histories page instead of
  producing one unbounded list.
- **Popup item metadata** shown alongside each entry.

### Changed

- The sync, crypto, and model layer (`CloudSyncEngine`, `CryptoVault`,
  `SyncRecord`, `ContentSensitivity`, and friends) is now also exposed as
  a standalone `ExtendoCore` Swift package. The app target still compiles
  those sources directly and does not depend on the package.

### Fixed

- **Builds without an Apple Developer team no longer crash on launch.**
  `CKContainer(identifier:)` traps rather than throwing when the
  `com.apple.developer.icloud-services` entitlement is absent, which took
  down the app at `applicationDidFinishLaunching`. Such builds now start
  normally with cloud sync disabled; entitled builds are unaffected. This
  also unblocked CI, which had been failing on every run since 2026-05-19.
- DMG installer window: removed duplicated icon labels, corrected the
  background for the title bar inset, and added a Retina asset.

## [1.1.1] - 2026-05-18 (macOS build 5, iOS build 5)

### Added

- **Push-based iCloud sync.** Both the Mac and iOS apps now register a
  silent `CKDatabaseSubscription` and listen for remote notifications, so
  a copy on one device wakes the others within a few seconds instead of
  waiting for the user to pull-to-refresh or relaunch.
- **iOS multiselect.** Tap the new check button in the top bar to enter
  selection mode, pick any number of items (or "All"), then hide or
  delete them in one batch from the bottom toolbar.
- **"Wipe iCloud history" action** on both platforms — Settings →
  Advanced on macOS, the About sheet on iOS. Deletes the
  `ClipboardHistory` zone in your private iCloud database and clears
  the local cache. Handy after a desync or for clearing test data
  before a demo.
- About sheet on iOS is reachable from the toolbar info button.

### Removed

- **Widget extension + lock-screen Live Activity.** The
  `extendo-widgets.appex` target, `LiveActivityCoordinator`, and the
  "Pin to Lock Screen" card on the iOS About sheet are all gone in
  1.1.1. Live Activities + Dynamic Island + Home Screen widgets are
  deferred to a later release; the design notes live in
  `docs/ROADMAP.md` so they don't get lost.

### Fixed

- Sync settings pane on macOS no longer perma-shows "Checking…" /
  Container "(unknown)" / "Never" when sync is actually working. Was
  caused by `NSApp.delegate as? AppDelegate` returning nil under
  `@NSApplicationDelegateAdaptor` + the SwiftUI Settings scene; now uses
  a direct `AppDelegate.shared` handle.
- Records can no longer silently fail to decode on devices without
  iCloud Keychain. Clipboard payload moved from
  `CKRecord.encryptedValues` (which requires iCloud Keychain on every
  device) to plain CKRecord fields. Records written by 1.1.0 still
  decode via a fallback path.
- Sync decode/fetch/upload errors now log in Release builds, not just
  Debug, so this class of bug is no longer invisible in App Store
  builds.

### Submission notes

- `aps-environment` is now `production` in both `extendo.entitlements`
  and `extendo-ios.entitlements`. Silent pushes route through the
  production APNs gateway in both archived builds. Local Debug runs
  no longer receive silent pushes — manual fetch still works.
- `ITSAppUsesNonExemptEncryption=false` is declared on both
  `extendo/Info.plist` and `extendo-ios/Info.plist`. CryptoKit
  AES-GCM use qualifies for the exemption (no proprietary crypto
  ships in the binary), so App Store Connect won't surface the
  encryption questionnaire on upload.

## [1.1.0] - 2026-05-15 (macOS build 4)

### Removed

- Auto-paste-on-selection. Picking an item from the popup now copies it
  to the system clipboard; press ⌘V to paste, as in any standard
  clipboard manager.
- Popup caret anchoring. The popup now anchors at the mouse cursor.
- Accessibility permission prompt and "Enable Accessibility…" menu item.

### Why

Apple App Store guideline 2.4.5 does not permit using the Accessibility
framework for non-accessibility features. The previous build used it for
auto-paste (synthesizing Cmd+V) and caret-anchored positioning, which
caused the Mac App Store review to reject build 2. Both features are now
gone and the app no longer requests Accessibility permission.

## [0.1.0] - 2025-01-30

### Added

- Initial release of extendo
- Clipboard history tracking for the last 5 text items
- Global keyboard shortcuts (Cmd+Option+1 through Cmd+Option+5) for quick pasting
- Menu bar interface for viewing and managing clipboard history
- Settings window for customizing keyboard shortcuts
- Localization support (English)
- Smart deduplication - existing items move to top instead of creating duplicates
- Individual item removal from history
- Clear all history option
- Automatic accessibility permission prompting
- DMG installer with drag-to-Applications workflow

### Technical

- Clipboard monitoring via NSPasteboard polling (0.5s interval)
- Global hotkeys via CGEvent tap
- Simulated paste via CGEvent keyboard events
- Menu bar only app (no dock icon) via LSUIElement
- macOS 12.0+ support
