# R1 Remote

macOS menu bar app that remaps a cheap Bluetooth scroll ring (R1) to arbitrary actions.

The R1 is a BLE HID digitizer ring with a joystick (4 directions), OK button, and camera button. On macOS the digitizer events don't route through the keyboard subsystem, so standard remapping tools can't intercept them. This app uses IOKit directly to read raw HID reports, classify them into gestures, and dispatch configurable actions.

## Install

```
make install
```

This builds a Release `.app` and copies it to `/Applications`. On first launch, a setup window will prompt you to grant the required permissions.

Other targets: `make build`, `make run`, `make uninstall`, `make clean`.

## Permissions

- **Accessibility** — to post simulated keystrokes and intercept media keys
- **Input Monitoring** — to read HID reports from the ring

The app prompts for these on first launch.

## Configuration

Config lives at `~/Library/Application Support/R1Remote/config.json`. Click **Edit Config...** in the menu bar dropdown to open it, then **Reload Config** after editing.

### Gestures

| Gesture | Ring action |
|---------|------------|
| `swipe_up` | Joystick up (short flick) |
| `swipe_down` | Joystick down (short flick) |
| `swipe_left` | Joystick left (short flick) |
| `swipe_right` | Joystick right (short flick) |
| `long_up` | Joystick up (hold) |
| `long_down` | Joystick down (hold) |
| `long_left` | Joystick left (hold) |
| `long_right` | Joystick right (hold) |
| `ok_click` | OK button press |
| `ok_double_click` | OK button double press |
| `ok_long_press` | OK button hold |
| `camera_click` | Camera button press |
| `camera_long_press` | Camera button hold |

### Action types

**Keystroke** — simulate a key press with optional modifiers:
```json
{ "type": "keystroke", "key": "space", "modifiers": ["cmd", "shift"] }
```

Modifiers: `cmd`, `shift`, `opt`/`option`/`alt`, `ctrl`/`control`, `fn`

Keys: `a`-`z`, `0`-`9`, `return`, `space`, `tab`, `escape`, `delete`,
`up_arrow`, `down_arrow`, `left_arrow`, `right_arrow`, `f1`-`f20`,
`volume_up`, `volume_down`, `mute`, `home`, `end`, `page_up`, `page_down`,
`grave`, `minus`, `equal`, `left_bracket`, `right_bracket`, `comma`, `period`, `slash`, `backslash`, `semicolon`, `quote`

**Shell command**:
```json
{ "type": "shell", "command": "open -a Safari" }
```

**Apple Shortcut**:
```json
{ "type": "shortcut", "name": "My Shortcut Name" }
```

## How it works

The R1 ring connects as a BLE HID device (VID `0x5d6`, PID `0x22c`). It sends digitizer reports (touch/swipe coordinates) and consumer control reports (camera/volume). This app reads raw HID reports via IOKit, classifies them into gestures with a state machine, and dispatches the configured action. A CGEvent tap intercepts and suppresses the media key events that macOS would otherwise fire from the ring's consumer control reports.

## Hardware

Tested with the R1 Bluetooth scroll ring (sometimes sold as a "TikTok scroll ring"). The ring must be paired via Bluetooth before use. Any BLE HID ring with the same VID/PID should work.
