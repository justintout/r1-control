import Foundation

// MARK: - Gestures

enum R1Gesture: String, CaseIterable, Codable, Hashable {
    case swipeUp = "swipe_up"
    case swipeDown = "swipe_down"
    case swipeLeft = "swipe_left"
    case swipeRight = "swipe_right"
    case longUp = "long_up"
    case longDown = "long_down"
    case longLeft = "long_left"
    case longRight = "long_right"
    case okClick = "ok_click"
    case okDoubleClick = "ok_double_click"
    case okLongPress = "ok_long_press"
    case cameraClick = "camera_click"
    case cameraLongPress = "camera_long_press"

    var displayName: String {
        switch self {
        case .swipeUp:         return "Swipe Up"
        case .swipeDown:       return "Swipe Down"
        case .swipeLeft:       return "Swipe Left"
        case .swipeRight:      return "Swipe Right"
        case .longUp:          return "Long Up"
        case .longDown:        return "Long Down"
        case .longLeft:        return "Long Left"
        case .longRight:       return "Long Right"
        case .okClick:         return "OK Click"
        case .okDoubleClick:   return "OK Double Click"
        case .okLongPress:     return "OK Long Press"
        case .cameraClick:     return "Camera Click"
        case .cameraLongPress: return "Camera Long Press"
        }
    }
}

// MARK: - Actions

enum R1Action: Codable, Equatable {
    case shell(command: String)
    case keystroke(key: String, modifiers: [String])
    case shortcut(name: String)

    var shortDescription: String {
        switch self {
        case .shell(let cmd):
            let truncated = cmd.count > 30 ? String(cmd.prefix(30)) + "…" : cmd
            return "⌘ \(truncated)"
        case .keystroke(let key, let mods):
            let modStr = mods.joined(separator: "+")
            return "⌨ \(modStr.isEmpty ? key : modStr + "+" + key)"
        case .shortcut(let name):
            return "⚡ \(name)"
        }
    }

    // Custom Codable to get a clean JSON format
    enum CodingKeys: String, CodingKey {
        case type, command, key, modifiers, name
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .shell(let command):
            try container.encode("shell", forKey: .type)
            try container.encode(command, forKey: .command)
        case .keystroke(let key, let modifiers):
            try container.encode("keystroke", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(modifiers, forKey: .modifiers)
        case .shortcut(let name):
            try container.encode("shortcut", forKey: .type)
            try container.encode(name, forKey: .name)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "shell":
            let command = try container.decode(String.self, forKey: .command)
            self = .shell(command: command)
        case "keystroke":
            let key = try container.decode(String.self, forKey: .key)
            let modifiers = try container.decodeIfPresent([String].self, forKey: .modifiers) ?? []
            self = .keystroke(key: key, modifiers: modifiers)
        case "shortcut":
            let name = try container.decode(String.self, forKey: .name)
            self = .shortcut(name: name)
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: container,
                                                    debugDescription: "Unknown action type: \(type)")
        }
    }
}

// MARK: - HID Report

struct R1Report {
    let reportID: UInt32
    let data: [UInt8]
    let timestamp: Date

    var isReportID2: Bool { reportID == 2 }
    var isReportID4: Bool { reportID == 4 }

    // Report ID 2: [report_id, flags, X_lo, X_hi, Y_lo, Y_hi]
    var flags: UInt8? { isReportID2 && data.count >= 2 ? data[1] : nil }
    var tipDown: Bool { flags == 0x11 }
    var tipUp: Bool { flags == 0x01 }

    var xCoord: UInt16? {
        guard isReportID2, data.count >= 4 else { return nil }
        return UInt16(data[2]) | (UInt16(data[3]) << 8)
    }

    var yCoord: UInt16? {
        guard isReportID2, data.count >= 6 else { return nil }
        return UInt16(data[4]) | (UInt16(data[5]) << 8)
    }

    // Report ID 4: [report_id, code]
    var cameraCode: UInt8? {
        guard isReportID4, data.count >= 2 else { return nil }
        return data[1]
    }
}

// MARK: - Config

struct R1Config: Codable {
    var actions: [R1Gesture: R1Action]

    static let configDir = NSHomeDirectory() + "/Library/Application Support/R1Remote"
    static let configPath = configDir + "/config.json"

    static func defaultConfig() -> R1Config {
        R1Config(actions: [
            .swipeUp:         .keystroke(key: "up_arrow", modifiers: []),
            .swipeDown:       .keystroke(key: "down_arrow", modifiers: []),
            .swipeLeft:       .keystroke(key: "left_arrow", modifiers: []),
            .swipeRight:      .keystroke(key: "right_arrow", modifiers: []),
            .longUp:          .keystroke(key: "volume_up", modifiers: []),
            .longDown:        .keystroke(key: "volume_down", modifiers: []),
            .longLeft:        .keystroke(key: "left_arrow", modifiers: ["cmd"]),
            .longRight:       .keystroke(key: "right_arrow", modifiers: ["cmd"]),
            .okClick:         .keystroke(key: "return", modifiers: []),
            .okDoubleClick:   .keystroke(key: "escape", modifiers: []),
            .okLongPress:     .keystroke(key: "space", modifiers: ["cmd"]),
            .cameraClick:     .keystroke(key: "space", modifiers: []),
            .cameraLongPress: .shell(command: "open -a 'Shortcuts'"),
        ])
    }

    static func load() -> R1Config {
        let fileExists = FileManager.default.fileExists(atPath: configPath)

        if !fileExists {
            let config = defaultConfig()
            config.save()
            return config
        }

        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: configPath))
        } catch {
            print("[R1Remote] Failed to read config file: \(error)")
            return defaultConfig()
        }

        do {
            return try JSONDecoder().decode(R1Config.self, from: data)
        } catch {
            print("[R1Remote] Failed to decode config JSON: \(error)")
            return defaultConfig()
        }
    }

    func save() {
        do {
            try FileManager.default.createDirectory(atPath: R1Config.configDir,
                                                     withIntermediateDirectories: true)
        } catch {
            print("[R1Remote] Failed to create config directory: \(error)")
            return
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self) else { return }
        do {
            try data.write(to: URL(fileURLWithPath: R1Config.configPath))
        } catch {
            print("[R1Remote] Failed to write config file: \(error)")
        }
    }
}
