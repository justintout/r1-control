import Foundation
import Carbon.HIToolbox
import AppKit

class ActionDispatcher {
    func execute(_ action: R1Action) {
        switch action {
        case .shell(let command):
            executeShell(command)
        case .keystroke(let key, let modifiers):
            executeKeystroke(key: key, modifiers: modifiers)
        case .shortcut(let name):
            executeShortcut(name)
        }
    }

    // MARK: - Shell

    private func executeShell(_ command: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-c", command]
            process.environment = ProcessInfo.processInfo.environment
            do {
                try process.run()
            } catch {
                print("[R1Remote] Shell error: \(error)")
            }
        }
    }

    // MARK: - Keystrokes

    // Virtual key codes for modifier keys
    private static let modifierKeyCodes: [(flag: CGEventFlags, keyCode: CGKeyCode)] = [
        (.maskControl,    0x3B),  // left control
        (.maskAlternate,  0x3A),  // left option
        (.maskShift,      0x38),  // left shift
        (.maskCommand,    0x37),  // left command
        (.maskSecondaryFn, 0x3F), // fn
    ]

    private func executeKeystroke(key: String, modifiers: [String]) {
        guard let keyCode = keyCodeMap[key.lowercased()] else {
            print("[R1Remote] Unknown key: \(key)")
            return
        }

        var flags: CGEventFlags = []
        for mod in modifiers {
            switch mod.lowercased() {
            case "cmd", "command":   flags.insert(.maskCommand)
            case "shift":            flags.insert(.maskShift)
            case "opt", "option", "alt": flags.insert(.maskAlternate)
            case "ctrl", "control":  flags.insert(.maskControl)
            case "fn":               flags.insert(.maskSecondaryFn)
            default: print("[R1Remote] Unknown modifier: \(mod)")
            }
        }

        let source = CGEventSource(stateID: .hidSystemState)

        // Post modifier key-down events so the system's modifier state machine
        // knows these modifiers are held. Without this, some macOS versions
        // ignore the flags on the main key event.
        var activeFlags: CGEventFlags = []
        for (flag, modKeyCode) in Self.modifierKeyCodes where flags.contains(flag) {
            activeFlags.insert(flag)
            if let modDown = CGEvent(keyboardEventSource: source, virtualKey: modKeyCode, keyDown: true) {
                modDown.flags = modDown.flags.union(activeFlags)
                modDown.post(tap: .cghidEventTap)
            }
        }

        // Post the actual key event with all modifier flags
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            print("[R1Remote] Failed to create CGEvent")
            return
        }
        keyDown.flags = keyDown.flags.union(flags)
        keyUp.flags = keyUp.flags.union(flags)
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)

        // Post modifier key-up events in reverse order
        for (flag, modKeyCode) in Self.modifierKeyCodes.reversed() where flags.contains(flag) {
            activeFlags.remove(flag)
            if let modUp = CGEvent(keyboardEventSource: source, virtualKey: modKeyCode, keyDown: false) {
                modUp.flags = modUp.flags.union(activeFlags)
                modUp.post(tap: .cghidEventTap)
            }
        }
    }

    // MARK: - Shortcuts

    private func executeShortcut(_ name: String) {
        // Use the shortcuts CLI to run an Apple Shortcut by name
        executeShell("shortcuts run '\(name.replacingOccurrences(of: "'", with: "'\\''"))'")
    }

    // MARK: - Key Code Map

    // Common virtual key codes (CGKeyCode values)
    private let keyCodeMap: [String: CGKeyCode] = [
        // Letters
        "a": 0x00, "b": 0x0B, "c": 0x08, "d": 0x02, "e": 0x0E,
        "f": 0x03, "g": 0x05, "h": 0x04, "i": 0x22, "j": 0x26,
        "k": 0x28, "l": 0x25, "m": 0x2E, "n": 0x2D, "o": 0x1F,
        "p": 0x23, "q": 0x0C, "r": 0x0F, "s": 0x01, "t": 0x11,
        "u": 0x20, "v": 0x09, "w": 0x0D, "x": 0x07, "y": 0x10,
        "z": 0x06,

        // Numbers
        "0": 0x1D, "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15,
        "5": 0x17, "6": 0x16, "7": 0x1A, "8": 0x1C, "9": 0x19,

        // Special keys
        "return": 0x24, "enter": 0x24,
        "tab": 0x30,
        "space": 0x31,
        "delete": 0x33, "backspace": 0x33,
        "escape": 0x35, "esc": 0x35,
        "forward_delete": 0x75,

        // Arrow keys
        "up_arrow": 0x7E, "up": 0x7E,
        "down_arrow": 0x7D, "down": 0x7D,
        "left_arrow": 0x7B, "left": 0x7B,
        "right_arrow": 0x7C, "right": 0x7C,

        // Function keys
        "f1": 0x7A, "f2": 0x78, "f3": 0x63, "f4": 0x76,
        "f5": 0x60, "f6": 0x61, "f7": 0x62, "f8": 0x64,
        "f9": 0x65, "f10": 0x6D, "f11": 0x67, "f12": 0x6F,
        "f13": 0x69, "f14": 0x6B, "f15": 0x71, "f16": 0x6A,
        "f17": 0x40, "f18": 0x4F, "f19": 0x50, "f20": 0x5A,

        // Media keys
        "volume_up": 0x48, "volume_down": 0x49, "mute": 0x4A,

        // Navigation
        "home": 0x73, "end": 0x77,
        "page_up": 0x74, "page_down": 0x79,

        // Punctuation
        "minus": 0x1B, "equal": 0x18,
        "left_bracket": 0x21, "right_bracket": 0x1E,
        "semicolon": 0x29, "quote": 0x27,
        "comma": 0x2B, "period": 0x2F,
        "slash": 0x2C, "backslash": 0x2A,
        "grave": 0x32,
    ]
}
