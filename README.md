<p align="center">
  <img src="icon.png" width="128" alt="ClipboardManager icon">
</p>

<h1 align="center">ClipboardManager</h1>

<p align="center">
  A lightweight macOS menu-bar clipboard manager with pinning and optional phone sync.<br>
  Includes <b>Clip Sync</b>, a tiny Android companion app.
</p>

---

## Features

**Mac app**

- 📋 Keeps your last 20 clipboard entries
- 📌 Pin up to 5 items. Pinned items sit in their own section and never count toward the 20-item cap
- ⌨️ Global shortcut to open the history from any app (default `⌘⇧V`, configurable)
- 🔢 Press `1`–`9` to pick an item
- 🎯 Returns focus to the app you were in, so you can just press `⌘V`
- 📱 **Phone Sync** (optional): share clipboard text with an Android phone over your Wi-Fi. No cloud and no account
- 🔔 Text sent from your phone arrives as a notification with a **Copy** button
- 🚀 Launch at login
- 🔇 Menu-bar only, no Dock icon
- 🔒 No Accessibility or Input Monitoring permissions needed

**Android app (Clip Sync)**

- Scan a QR code from the Mac to pair, with no typing
- Select text in any app, then choose **Send to computer** from the text-selection menu (also in the Share sheet)
- Browse the Mac's pinned items and history, and tap one to copy it on the phone

## Requirements

| | |
|---|---|
| Mac | macOS 11 (Big Sur) or later, Apple Silicon |
| Build tools | Xcode Command Line Tools (`swiftc`) |
| Android (optional) | Android 7.0+ (API 24); Google Play services for the QR scanner |
| Network (Phone Sync) | Mac and phone on the same Wi-Fi |

## Download

Prebuilt files are on the [Releases page](https://github.com/sma6871/clipboard-manager-mac/releases):

| Platform | File |
|---|---|
| macOS (Apple Silicon) | `ClipboardManager-<version>-macos-arm64.dmg` |
| Android | `ClipSync-<version>-android.apk` (debug-signed; allow installs from unknown sources) |

Releases are built automatically by GitHub Actions when a tag like `v1.0.0` is pushed.

## Installation

### Mac (from source)

```bash
git clone git@github.com:sma6871/clipboard-manager-mac.git
cd clipboard-manager-mac
./build.sh
```

This produces `ClipboardManager.app` (drag to `/Applications`) and `ClipboardManager.dmg` (installer with an Applications shortcut).

The app is ad-hoc signed. If macOS blocks the first launch, right-click the app and choose **Open**.

### Android

Open the [`android/`](android) folder in Android Studio and run it, or build from the command line:

```bash
cd android
gradle assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

## Usage

### Clipboard history

- Click the 📎 icon in the menu bar, or press `⌘⇧V`, to open the history.
- Click an item to copy it. Focus returns to your previous app, so press `⌘V` to paste.
- **Pin / unpin:** hold `⌥ Option` while clicking an item.

### Phone Sync

1. On the Mac, tick **Phone Sync (same Wi-Fi)** in the menu. A dialog shows a QR code, the address and a 6-digit PIN.
2. On the phone, open **Clip Sync** and tap **Scan QR code from computer**. The address and PIN are filled in automatically.
3. Send text to the Mac:
   - Select text in any app and tap **Send to computer** in the menu. If it isn't listed, check the ⋮ overflow menu.
   - Or use the Share sheet, or type text in the Clip Sync app.
4. On the Mac a notification appears. Click **Copy**, or click the notification, to put the text on your clipboard. It is also added to your history.
5. To get Mac clips on the phone, open Clip Sync and tap any item to copy it.

You can also scan the QR code with the phone's normal camera. It opens a small web page with the same features, with no app needed.

> [!NOTE]
> The PIN changes every time you turn Phone Sync on, so re-scan the QR code after restarting it.

### Global shortcuts

| Shortcut | Keys |
|---|---|
| Option + Space | `⌥Space` |
| Option + C | `⌥C` |
| Command + Shift + V | `⌘⇧V` (default) |
| Command + Option + V | `⌘⌥V` |

### Settings

| Option | Description |
|---|---|
| Phone Sync | Start or stop the local sync server (off by default) |
| Launch at Login | Start ClipboardManager when you log in |
| Clear History | Remove recent entries (pinned items are kept) |

## Privacy and security

- Everything is local. Clipboard data is stored in the app's preferences and never leaves your machine unless you turn on Phone Sync.
- **Phone Sync** is off by default. When on, it serves plain HTTP on your local network, protected by a random 6-digit PIN. After 5 wrong attempts a client is locked out for 60 seconds. Turn it off, or quit the app, to stop the server. Use it only on networks you trust.
- macOS may ask once to allow incoming connections, and to allow notifications.

## Project structure

```
main.swift        Menu bar app, history, pinning, shortcuts, notifications
PhoneSync.swift   Local HTTP server, QR code, web page
build.sh          Builds the .app bundle and .dmg
android/          Clip Sync Android app (Kotlin, Jetpack Compose)
```

## License

MIT
