# StayActive

**English** | [简体中文](README.zh-CN.md)

A tiny macOS menu bar app that keeps your Mac from going idle: no screen saver, no screen lock, and chat apps stay "Active". It turns itself off on a schedule so the screen does not stay unlocked forever.

## How it works

- Holds a display-sleep assertion while it is on.
- After 1 minute without keyboard or mouse input, it moves the pointer 1 px and back, which resets the system idle timer (`HIDIdleTime`). It does nothing while you are using the Mac.
- **Auto Turn Off** stops it after 30 min / 1 / 2 / 4 / 8 hours or at a specific time (default: after 8 hours).

## Install

1. Download `StayActive-<version>.zip` from [Releases](https://github.com/eraop/stay-active/releases) and unzip it.
2. Open **StayActive**. The app is ad hoc signed and not notarized; if macOS blocks it, go to **System Settings → Privacy & Security → Open Anyway**.
3. Click **Move to Applications**.
4. Click the coffee cup in the menu bar → **Turn On** → **Open Settings**, and enable StayActive under **Accessibility**. Quit and reopen StayActive, then turn it on.

After each update, remove StayActive from **Accessibility** and add it again: macOS ties the permission to the exact build.

## Menu

| Item | Meaning |
|---|---|
| ● On / ○ Off | Current state (filled cup = on) |
| Auto off | When it will turn off |
| System idle | Seconds since the last input; stays under ~60 while on |
| Accessibility | ✗ means it can only prevent sleep, not the screen lock |
| Last nudge | Time of the last pointer nudge and whether it reset the idle timer |
| View Log | Opens `~/Library/Logs/StayActive.log` (cleared when turned off) |

## Development

Requires macOS 13+ and the Xcode command line tools.

```bash
scripts/build.sh                 # dist/StayActive.app and dist/StayActive-<version>.zip
scripts/make_icon.sh             # regenerate Resources/AppIcon.icns
```

Generated folders (ignored by Git, safe to delete; the scripts recreate them):

| Folder | Contents |
|---|---|
| `build/` | Intermediates: per-architecture binaries and the icon set |
| `dist/` | Output: `StayActive.app`, `StayActive-<version>.zip` and its `.sha256` |

### Releasing

The version lives in `scripts/build.sh` (`APP_VERSION`, `BUILD_VERSION`).

```bash
scripts/bump_version.sh 1.0.1    # sets APP_VERSION, increments BUILD_VERSION
```

Commit and push to `main`. The [workflow](.github/workflows/build.yml) builds every push and pull request; when `APP_VERSION` has no matching tag yet, it creates the tag and a GitHub release with the zip and its SHA-256.
