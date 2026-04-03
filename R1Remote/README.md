# R1 Remote

macOS menu bar app that remaps your R1 Bluetooth scroll ring to arbitrary actions.

## Setup

1. Open `R1Remote.xcodeproj` in Xcode
2. Build and run (⌘R)
3. Grant **Input Monitoring** permission when prompted (System Settings → Privacy & Security → Input Monitoring)
4. Grant **Accessibility** permission if using keystroke simulation (System Settings → Privacy & Security → Accessibility)
5. Pair your R1 ring via Bluetooth if not already paired

## Configuration

Config lives at `~/Library/Application Support/R1Remote/config.json`. Click **Edit Config…** in the menu bar dropdown to open it. After editing, click **Reload Config** or restart the app.

### Default config

```json
{
  "actions": {
    "swipe_up": { "type": "keystroke", "key": "up_arrow", "modifiers": [] },
    "swipe_down": { "type": "keystroke", "key": "down_arrow", "modifiers": [] },
    "swipe_left": { "type": "keystroke", "key": "left_arrow", "modifiers": [] },
    "swipe_right": { "type": "keystroke", "key": "right_arrow", "modifiers": [] },
    "ok_click": { "type": "keystroke", "key": "return", "modifiers": [] },
    "camera_click": { "type": "keystroke", "key": "space", "modifiers": [] },
    "camera_long_press": { "type": "shortcut", "name": "My Shortcut" }
  }
}
```

### Available gestures

| Gesture | Ring action |
|---------|------------|
| `swipe_up` | Joystick up (short) |
| `swipe_down` | Joystick down (short) |
| `swipe_left` | Joystick left (short) |
| `swipe_right` | Joystick right (short) |
| `ok_click` | OK button press |
| `camera_click` | Camera button short press |
| `camera_long_press` | Camera button long press |

### Action types

**Keystroke** — simulate a key press with optional modifiers:
```json
{ "type": "keystroke", "key": "space", "modifiers": ["cmd", "shift"] }
```

Available modifiers: `cmd`, `shift`, `opt`/`option`/`alt`, `ctrl`/`control`, `fn`

Available keys: `a`-`z`, `0`-`9`, `return`, `space`, `tab`, `escape`, `delete`,
`up_arrow`, `down_arrow`, `left_arrow`, `right_arrow`, `f1`-`f20`,
`volume_up`, `volume_down`, `mute`, `home`, `end`, `page_up`, `page_down`,
and common punctuation (`minus`, `equal`, `comma`, `period`, `slash`, etc.)

**Shell command** — run any shell command:
```json
{ "type": "shell", "command": "open -a Safari" }
```

**Apple Shortcut** — run a Shortcut by name:
```json
{ "type": "shortcut", "name": "My Shortcut Name" }
```

### Example: presentation controller

```json
{
  "actions": {
    "swipe_up": { "type": "keystroke", "key": "up_arrow", "modifiers": [] },
    "swipe_down": { "type": "keystroke", "key": "down_arrow", "modifiers": [] },
    "swipe_left": { "type": "keystroke", "key": "left_arrow", "modifiers": [] },
    "swipe_right": { "type": "keystroke", "key": "right_arrow", "modifiers": [] },
    "ok_click": { "type": "keystroke", "key": "space", "modifiers": [] },
    "camera_click": { "type": "keystroke", "key": "escape", "modifiers": [] },
    "camera_long_press": { "type": "shell", "command": "open -a 'Keynote'" }
  }
}
```

## How it works

The R1 ring connects as a BLE HID digitizer device (VID `0x5d6`, PID `0x22c`). It sends
touch/swipe events on HID Usage Page 0x0D (Digitizer) and camera events on a separate
report ID. This app uses IOKit's `IOHIDManager` to read raw HID reports, classifies them
into gestures via a state machine, and dispatches the configured action.

## Permissions required

- **Input Monitoring** — to read HID reports from the ring
- **Accessibility** — to post simulated keystrokes via CGEvent
