# Stay Active

**English** | [简体中文](README.zh-CN.md)

A tiny macOS menu bar app that keeps your Mac from going idle. While you are away it moves the pointer the way you would, so macOS and every app treat you as present: no screen saver or screen lock, and apps that track activity keep you "Active". It turns itself off on a schedule so the Mac does not stay unlocked forever.

## How it works

- Holds a display-sleep assertion while it is on.
- After 1 minute without keyboard or mouse input, it moves the pointer 1 px and back, which counts as your input everywhere: it resets the system idle timer (`HIDIdleTime`) and the last-input time that apps read. It does nothing while you are using the Mac.
- **Auto Turn Off** stops it after 30 min / 1 / 2 / 4 / 8 hours or at a specific time (default: after 8 hours).

## Install

1. Download `StayActive-<version>.zip` from [Releases](https://github.com/eraop/stay-active/releases) and unzip it.
2. Open **Stay Active**. The app is self-signed and not notarized; if macOS blocks it, go to **System Settings → Privacy & Security → Open Anyway**.
3. Click **Move to Applications**.
4. Click the coffee cup in the menu bar → **Turn On** → **Open Settings**, and enable Stay Active under **Accessibility**. Quit and reopen Stay Active, then turn it on.

Updates keep the Accessibility permission. Coming from 1.0.2 or earlier, remove Stay Active from **Accessibility** and add it again once.

## Menu

| Item | Meaning |
|---|---|
| ● On / ○ Off | Current state (filled cup = on) |
| Auto off | When it will turn off |
| System idle | Seconds since the last input; stays under ~60 while on |
| Accessibility | Required: without it Stay Active will not turn on, and it turns off if the permission is lost |
| Last nudge | Time of the last pointer nudge and whether it reset the idle timer |
| Version | Installed version and build number |
| View Log | Opens `~/Library/Logs/StayActive.log` (cleared when turned off) |

## Development

Requires macOS 13+ and the Xcode command line tools.

```bash
scripts/build.sh                 # "dist/Stay Active.app" and dist/StayActive-<version>.zip
scripts/make_icon.sh             # regenerate Resources/AppIcon.icns
```

Generated folders (ignored by Git, safe to delete; the scripts recreate them):

| Folder | Contents |
|---|---|
| `build/` | Intermediates: per-architecture binaries and the icon set |
| `dist/` | Output: `Stay Active.app`, `StayActive-<version>.zip` and its `.sha256` |

### Signing

Every build is signed with one self-signed certificate, so macOS keeps the Accessibility permission across updates. `scripts/make_signing_cert.sh` creates it once in `~/.stay-active-signing` (`signing.p12` and `signing.password`); keep both private and backed up, because a new certificate makes users grant Accessibility again. `scripts/build.sh` signs with it automatically, or with `SIGNING_P12` and `SIGNING_PASSWORD`, and falls back to ad hoc with a warning.

CI reads the certificate from the repository secrets `SIGNING_CERT_P12` (base64 of `signing.p12`) and `SIGNING_CERT_PASSWORD`; a release fails without them.

### Releasing

The version lives in `scripts/build.sh` (`APP_VERSION`, `BUILD_VERSION`).

```bash
scripts/bump_version.sh 1.0.1    # sets APP_VERSION, increments BUILD_VERSION
```

Commit and push to `main`. The [workflow](.github/workflows/build.yml) builds every push and pull request; when `APP_VERSION` has no matching tag yet, it creates the tag and a GitHub release with the zip and its SHA-256.
