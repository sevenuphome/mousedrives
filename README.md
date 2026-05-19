# MouseDrives

MouseDrives is a small macOS utility for mapping gaming mouse buttons, built for devices like the Razer Naga V2 HyperSpeed.

It listens to HID input from the mouse and maps configured button usages to mouse clicks, keyboard shortcuts, typed text, or shell commands. It can run as a signed background app, so you can launch it from `/Applications` without keeping Terminal open.

## Install the App

Build and install the app:

```sh
./scripts/build-app.sh
rm -rf /Applications/MouseDrives.app
ditto dist/MouseDrives.app /Applications/MouseDrives.app
open /Applications/MouseDrives.app
```

The app runs in the background with no Dock icon. To stop it:

```sh
./stop-mousedrives.command
```

## Permissions

Allow `MouseDrives` in:

```text
System Settings > Privacy & Security > Input Monitoring
System Settings > Privacy & Security > Accessibility
```

Input Monitoring lets the app read the mouse side-button events. Accessibility lets it send mapped clicks, shortcuts, and key events.

## Configure Buttons

Config lives at:

```text
~/.config/mousedrives/config.json
```

Create a starter config:

```sh
swift run mousedrives install-config
```

Find button page and usage values:

```sh
swift run mousedrives listen
```

For noisy keyboard-style mouse buttons, inspect raw HID values:

```sh
swift run mousedrives listen-raw
```

## Actions

Map a button to a synthetic mouse click:

```json
{
  "page": 7,
  "usage": 30,
  "action": {
    "type": "mouseClick",
    "button": 4
  }
}
```

Map a button to a shortcut:

```json
{
  "page": 7,
  "usage": 31,
  "action": {
    "type": "shortcut",
    "key": "up",
    "modifiers": ["control"]
  }
}
```

Map a button to a shell command:

```json
{
  "page": 7,
  "usage": 32,
  "action": {
    "type": "shell",
    "command": "open -a 'Mission Control'"
  }
}
```

## Development

Build the command-line tool:

```sh
swift build
```

Run mappings from Terminal:

```sh
swift run mousedrives run
```

Build the signed app bundle:

```sh
./scripts/build-app.sh
```

To sign with an Apple Developer certificate:

```sh
SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./scripts/build-app.sh
```

The app icon source is `assets/MouseDrivesIcon.png`; the build script converts it into `MouseDrives.icns`.
