import Foundation
import IOKit
import IOKit.hid

let vendorID = 1494
let productID = 556

struct CapturedReport {
    let timestamp: Date
    let reportID: UInt32
    let length: Int
    let data: [UInt8]
    let typeStr: String
}

var currentGesture = ""
var capturedReports: [String: [CapturedReport]] = [:]
var capturing = false

let gestures = [
    "short_up",
    "short_down",
    "short_left",
    "short_right",
    "long_up",
    "long_down",
    "ok_single",
    "ok_double",
    "ok_long",
    "camera_single",
    "camera_long",
]

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

let matching: CFDictionary = [
    kIOHIDVendorIDKey as String: vendorID,
    kIOHIDProductIDKey as String: productID
] as CFDictionary

IOHIDManagerSetDeviceMatching(manager, matching)

let inputCallback: IOHIDReportCallback = { context, result, sender, type, reportID, report, reportLength in
    guard capturing else { return }
    let bytes = Array(UnsafeBufferPointer(start: report, count: reportLength))
    let typeStr: String
    switch type.rawValue {
    case 0:  typeStr = "INPUT"
    case 1:  typeStr = "OUTPUT"
    case 2:  typeStr = "FEATURE"
    default: typeStr = "UNKNOWN(\(type.rawValue))"
    }
    let r = CapturedReport(timestamp: Date(), reportID: reportID, length: reportLength, data: bytes, typeStr: typeStr)
    if capturedReports[currentGesture] == nil {
        capturedReports[currentGesture] = []
    }
    capturedReports[currentGesture]!.append(r)
    let hex = bytes.map { byte in String(format: "%02x", byte) }.joined(separator: " ")
    print("  \(typeStr) id=\(reportID) [\(hex)]")
    fflush(stdout)
}

IOHIDManagerRegisterInputReportCallback(manager, inputCallback, nil)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)

let openResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
if openResult != kIOReturnSuccess {
    print("Failed to open HID manager: \(openResult)")
    print("Grant Input Monitoring permission in System Settings > Privacy & Security")
    exit(1)
}

print("R1 Ring HID Capture Tool")
print("========================")
print("Connected to R1 (VID=0x5d6 PID=0x22c)\n")

func runCapture() {
    for gesture in gestures {
        currentGesture = gesture
        let label = gesture.replacingOccurrences(of: "_", with: " ").uppercased()
        print(">>> Perform: \(label)")
        print("    Press ENTER when ready, do the gesture, then press ENTER when done.")
        fflush(stdout)

        let _ = readLine()
        print("    Capturing... do the gesture now.")
        fflush(stdout)
        capturing = true

        let _ = readLine()
        capturing = false

        let count = capturedReports[gesture]?.count ?? 0
        print("    Captured \(count) reports for \(gesture)\n")
        fflush(stdout)
    }

    writeResults()
}

func writeResults() {
    var output = "R1 Ring HID Report Capture\n"
    output += "VID=0x5d6 (1494) PID=0x22c (556)\n"
    output += "Date: \(Date())\n"
    output += String(repeating: "=", count: 60) + "\n\n"

    for gesture in gestures {
        let label = gesture.replacingOccurrences(of: "_", with: " ").uppercased()
        output += "[\(label)]\n"
        if let reports = capturedReports[gesture] {
            for (i, r) in reports.enumerated() {
                let hex = r.data.map { byte in String(format: "%02x", byte) }.joined(separator: " ")
                output += "  \(i): \(r.typeStr) report_id=\(r.reportID) len=\(r.length) data=[\(hex)]\n"
            }
        } else {
            output += "  (no reports captured)\n"
        }
        output += "\n"
    }

    let path = "r1_hid_capture.txt"
    do {
        try output.write(toFile: path, atomically: true, encoding: .utf8)
        print("Results written to \(path)")
    } catch {
        print("Failed to write file: \(error)")
        print("\n--- RAW OUTPUT ---\n")
        print(output)
    }
}

DispatchQueue.global().async {
    runCapture()
    exit(0)
}

CFRunLoopRun()
