# Tack for macOS

A native macOS companion to [Tack for Windows](https://github.com/prajjwalyd/tack). It watches for new screenshots and pins them in a floating strip at the top of the screen.

## Requirements

- macOS 13 or later
- Xcode Command Line Tools (`xcode-select --install`)

## Build and run

```sh
swift run
```

The menu bar icon opens the strip and Settings. By default, Tack watches Desktop for screenshots. If macOS saves screenshots elsewhere, add that folder in Settings. The app leaves originals in place and shows the 12 newest screenshots. It recognizes PNG, JPEG, HEIC, TIFF, and GIF files whose names start with `Screenshot`, `Screen Shot`, or `Capture`.

## Source

- [App source](Sources/TackMac/TackMacApp.swift)
- [Swift package manifest](Package.swift)

This is an early Mac companion. Keyboard shortcuts, editing, file drop, expiry controls, phone sync, and automatic updates are not implemented yet. Download the working app from the [Tack for macOS release](https://github.com/dee-kshaa/tack-macos/releases/tag/v0.1.0-mac).

The project is MIT licensed; see the [upstream license](https://github.com/prajjwalyd/tack/blob/main/LICENSE).
