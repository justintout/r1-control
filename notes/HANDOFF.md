# R1 Remote — Claude Code Handoff

## Project Summary

R1 Remote is a macOS menu bar app that remaps a cheap Bluetooth "TikTok scroll ring" (the R1) to arbitrary actions on macOS. The ring is a BLE HID digitizer device. macOS sees it as a touch/stylus input, not a keyboard, so standard remapping tools (Karabiner, hidutil UserKeyMapping, skhd) cannot intercept most of its inputs. This app uses IOKit directly to read raw HID reports, classify them into gestures, and dispatch configurable actions.

## Current State

The project has a complete first-pass implementation as an Xcode project. It has NOT been compiled or tested yet. The user downloaded the tarball and will extract it. Your job is to get it building, fix any compilation issues, test it against the real hardware, and iterate.

## Hardware: R1 Bluetooth Scroll Ring

- **VID**: 0x5d6 (1494)
- **PID**: 0x22c (556)
- **BLE device name**: "R1"
- **Protocol**: Bluetooth Low Energy, HID profile
- **HID Usage Page**: 0x0D (Digitizer), specifically Usage 0x0042 (Tip Switch)
- **Camera button**: Separate Report ID 4

The ring has a small joystick (4 directions) plus an OK button and a Camera button. On iOS it works by simulating touch/swipe gestures via the Digitizer HID page (which is why iOS requires AssistiveTouch enabled). On macOS it pairs fine but the digitizer events don't route through the keyboard subsystem.

## HID Protocol (Fully Reverse-Engineered)

All data was captured using a custom Swift IOKit script (see `hid_capture.swift` if needed).

### Report ID 2 — Digitizer (6 bytes)

Format: `[report_id, flags, X_lo, X_hi, Y_lo, Y_hi]`

- `flags = 0x11`: tip down + in-range (touch active)
- `flags = 0x01`: in-range only (touch released)
- X, Y are little-endian uint16 coordinates
- Center position (neutral/rest): X = 0x03FE (1022), Y = 0x03FE (1022)

#### Gesture signatures from real capture data:

**Short swipe up**: tip down, X stays at center (0x03FE), Y increases over ~6 reports, then release (0x01).
Example Y sequence: 0x022D → 0x0275 → 0x02D5 → 0x034D → 0x03DD → 0x0554, then release.

**Short swipe down**: tip down, X stays at center, Y decreases over ~6 reports, then release.
Example Y sequence: 0x05C9 → 0x0581 → 0x0521 → 0x04A9 → 0x0419 → 0x02AA, then release.

**Short swipe left**: tip down, Y stays at center, X increases over ~5 reports, then release.
Example X sequence: 0x0261 → 0x02F7 → 0x03BF → 0x04B9 → 0x07EB, then release.

**Short swipe right**: tip down, Y stays at center, X decreases over ~5 reports, then release.
Example X sequence: 0x0595 → 0x04FF → 0x0437 → 0x033D → 0x0014, then release.

**Long up (volume up on iOS)**: same as short up but Y increments slowly by ~0x08 per report, many reports (30+). Continuous stream while held.

**Long down (volume down on iOS)**: same pattern, Y decrements by ~0x08 per report.

**OK single click**: tip down at exact center (X=0x03FE, Y=0x03FE), immediate release. Exactly 2 reports:
```
02 11 fe 03 fe 03
02 01 fe 03 fe 03
```

**OK double click**: two OK singles back-to-back. 4 reports.

**OK long press**: rapid tip down/up toggling at center coordinates. Continuous stream of alternating 0x11/0x01 reports at center. This is the "auto-liker" mode on TikTok.

### Report ID 4 — Camera (2 bytes)

Format: `[report_id, code]`

- `0x01` then `0x00`: camera single click (press + release)
- `0x08` then `0x00`: camera long press (press + release)

## Architecture

```
R1Remote/
├── R1Remote.xcodeproj/project.pbxproj   # Hand-written pbxproj, may need regeneration
├── R1Remote/
│   ├── R1RemoteApp.swift                 # @main SwiftUI app, AppDelegate, menu bar UI
│   ├── Info.plist                        # LSUIElement=true (menu bar only, no dock icon)
│   ├── R1Remote.entitlements             # Sandbox disabled
│   ├── Models/
│   │   └── Models.swift                  # R1Gesture enum, R1Action enum, R1Report struct, R1Config
│   └── HID/
│       ├── R1HIDManager.swift            # IOKit IOHIDManager wrapper, filtered by VID/PID
│       ├── GestureRecognizer.swift        # State machine: raw reports → R1Gesture
│       └── ActionDispatcher.swift         # Executes shell commands, CGEvent keystrokes, Shortcuts
└── README.md
```

### Key design decisions

1. **No sandbox** — required for IOKit HID access, CGEvent posting, and shell command execution.
2. **LSUIElement = true** — menu bar only app, no dock icon.
3. **NSApplicationDelegateAdaptor** — SwiftUI app lifecycle but with an NSApplicationDelegate for imperative menu bar setup.
4. **Config stored as JSON** at `~/Library/Application Support/R1Remote/config.json`.
5. **Gesture recognition** uses coordinate deltas (first touch vs last touch) to determine swipe direction, with a threshold to distinguish OK clicks (minimal movement) from swipes.
6. **Debouncing** at 150ms between gesture emissions to prevent double-fires.
7. **Three action types**: shell commands (via `/bin/zsh -c`), simulated keystrokes (via CGEvent), Apple Shortcuts (via `shortcuts run` CLI).

## Known Issues & Things To Verify

### Must verify on real hardware:

1. **Swipe direction polarity** — I derived up/down/left/right from the coordinate data, but I may have the mapping backwards. The gesture recognizer checks:
   - Y delta positive → swipe up
   - Y delta negative → swipe down
   - X delta positive → swipe left
   - X delta negative → swipe right
   
   This needs testing. If directions are inverted, swap the comparisons in `GestureRecognizer.classifyGesture()`.

2. **Long press vs short swipe differentiation** — Currently the recognizer does NOT distinguish long up/down (volume) from short up/down (scroll). Both emit swipeUp/swipeDown. If the user wants long press as separate gestures, the recognizer needs a report count or time threshold. The long presses produce many more reports (~30+) with small incremental changes (0x08 per report) vs short swipes which have ~6 reports with larger jumps.

3. **OK double click and OK long press** — Currently only `okClick` is recognized. OK double and OK long both fire as multiple okClick events. If distinct handling is needed, add a timer-based state machine: wait ~300ms after first OK release to see if a second press comes (double click), and count rapid toggles for long press detection.

4. **The Xcode project file (pbxproj)** — was hand-written. It may have issues with Xcode's expectations around UUIDs or missing settings. If it doesn't open cleanly, the simplest fix is: create a new macOS App project in Xcode (SwiftUI lifecycle, no storyboard), delete the generated files, and drag in the source files from the R1Remote/ directory. Or use `swift build` with a Package.swift instead.

### Potential compilation issues:

5. **IOKit imports** — `import IOKit.hid` should work on macOS but the IOHIDManager API is C-based and Swift bridging can be finicky across versions. The callback types (`IOHIDReportCallback`, `IOHIDDeviceCallback`) may have slightly different signatures depending on the SDK version.

6. **Carbon.HIToolbox** — imported in ActionDispatcher.swift for CGKeyCode. This is deprecated but still functional. If it causes warnings, the key codes can be defined as raw UInt16 constants instead.

7. **CGEvent permissions** — posting synthetic keyboard events requires Accessibility permission. The app should prompt for this, but the user may need to manually add it in System Settings → Privacy & Security → Accessibility.

## Config Format

```json
{
  "actions": {
    "swipe_up":          { "type": "keystroke", "key": "up_arrow", "modifiers": [] },
    "swipe_down":        { "type": "keystroke", "key": "down_arrow", "modifiers": [] },
    "swipe_left":        { "type": "keystroke", "key": "left_arrow", "modifiers": [] },
    "swipe_right":       { "type": "keystroke", "key": "right_arrow", "modifiers": [] },
    "ok_click":          { "type": "keystroke", "key": "return", "modifiers": [] },
    "camera_click":      { "type": "keystroke", "key": "space", "modifiers": [] },
    "camera_long_press": { "type": "shortcut", "name": "My Shortcut" }
  }
}
```

Action types:
- `{"type": "shell", "command": "..."}` — runs via `/bin/zsh -c`
- `{"type": "keystroke", "key": "...", "modifiers": ["cmd", "shift"]}` — CGEvent virtual key
- `{"type": "shortcut", "name": "..."}` — runs `shortcuts run '<name>'`

## User Context

- The user is Justin, a full-stack developer (Go/HTMX/TypeScript), works at Progressive Insurance on AI/software engineering. Prefers minimal frameworks, concise code.
- macOS user, has Xcode installed, comfortable with Swift but it's not his primary language.
- The ring is already paired and working at the Bluetooth level — the HID capture script confirmed connectivity and report data.
- He said "ios menubar app" but meant macOS (obviously, since it's a Mac menu bar).
- He wants this to be practical and functional, not over-engineered.

## Future Enhancements (not yet requested, but logical next steps)

- Distinguish long up/down as separate gestures (volume control mode)
- OK double-click and OK long-press as distinct gestures
- Per-application profiles (different mappings when different apps are focused)
- Login item registration (launch at startup)
- Swift Package Manager build as alternative to Xcode project
- Log viewer in the menu bar dropdown
- Notification on gesture fire (optional)
