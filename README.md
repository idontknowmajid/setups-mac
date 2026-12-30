# Setups

A small Mac app that puts all your Chrome windows back with one click: each window with its tabs and profile, on the right monitor, on the right desktop and in the right place.

**Try the demo: [setups-mac.pages.dev](https://setups-mac.pages.dev)**

![The main window with a sample setup](docs/main-window.png)

## Why

A work day with more than one monitor, several desktops, several Chrome profiles and a dozen windows takes a while to rebuild after a restart. Chrome's tab groups and session restore do not remember which Mission Control desktop a window belongs to. Setups does.

## What it does

- **Open**: reuses windows that are already open, opens the missing ones, moves each to its saved monitor, desktop and position, then walks through every desktop to confirm.
- **Multiple monitors**: every window goes back to the monitor it was on, for example an external display and the MacBook's own screen.
- **Look first**: before closing anything that is not part of the setup, it lists it and asks. Apps are asked to quit normally and are never forced.
- **Close everything**: saves a snapshot with the differences from your setup first, then closes. If the snapshot cannot be saved, nothing is closed. A snapshot can become the new setup later.
- **Multiple desktops**: spreads windows over the Mission Control desktops of your main monitor, adds the desktops a setup needs and removes the ones that end up empty.
- **Monitor unplugged**: offers to open the same layout, scaled down, on the MacBook's own desktops.
- **Hard to overwrite by accident**: replacing a setup takes a review and a second confirmation.
- **Copy link**: every saved tab has a button that copies its exact address.
- Menu bar panel, keyboard shortcuts, and an optional weekday 9:00 start.

![Progress, confirmation, notification and menu panels](docs/glass-panels.png)

## How it works

| Part | Role |
| --- | --- |
| `Sources/Setups.swift` | The app: SwiftUI and AppKit in one file, with a Liquid Glass sidebar and solid popups |
| `scripts/restore.js` | Opens, matches, moves and verifies windows |
| `scripts/snapshot.js` | Takes a snapshot, compares it with the setup, closes windows |
| `scripts/save.js` | Records the current windows as a setup |

The scripts use JavaScript for Automation, so there are no dependencies. Some parts that took work:

- **Knowing which desktop a window is on.** macOS has no public API for this. The scripts read it from private CoreGraphics calls (`CGSCopyManagedDisplaySpaces`, `CGSCopySpacesForWindows`).
- **Matching windows.** Open windows are paired with saved ones by how many tabs they share, best match first.
- **Adding and removing desktops.** This goes through Mission Control's accessibility actions, and each step is checked against what macOS reports.
- **Readable popups.** Popups are solid, so nothing shows through. `--glass <folder>` draws the real panels over bright, colourful and dark backdrops and saves pictures of the app's own windows, without Screen Recording access.

## Install

Needs macOS 26 or later, Google Chrome and the Xcode Command Line Tools.

```bash
zsh build.sh install
```

Then edit `~/Library/Application Support/Work Setup/setup.json`, which starts as a copy of the [sample](example/setup.json):

1. Replace `Studio Display` everywhere with your main monitor's name, as shown in System Settings > Displays. `Built-in Retina Display` is the MacBook's own screen.
2. In `profiles`, put each Chrome profile name next to its folder. `chrome://version` shows the folder at the end of "Profile Path".
3. Arrange your windows, open Setups and use Update to record them.

macOS asks for Accessibility (to move windows) and Automation (Chrome and System Events). Also turn off "Automatically rearrange Spaces based on most recent use" in Desktop & Dock settings.

The app is signed ad hoc unless you set `SIGN_ID` to your own signing identity. With ad hoc signing, macOS asks for permissions again after each rebuild.

## Checks

```bash
SETUPS_DIR="$PWD/example" build/Setups.app/Contents/MacOS/Setups --selftest
```

This runs the logic checks on the sample data. `--dry-run` on `restore.js` shows what would happen without changing anything.

## Limits

- Built for one person's workspace. It works with Google Chrome, not with other browsers.
- Desktops are saved for one main monitor. Windows on other monitors return to their place there, on the desktop that is showing. Used so far with a MacBook and one external monitor.
- It relies on private macOS calls, so a macOS update can break it.
- Names and colours of tab groups are not restored.

## Privacy

Setups and snapshots stay on your Mac, in the data folder above. They contain your tab addresses, so `.gitignore` keeps them out of the repository.
