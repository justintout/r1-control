import Foundation
import IOKit
import IOKit.hid
import CoreGraphics
import AppKit

class R1HIDManager {
    private let vendorID = 1494   // 0x5d6
    private let productID = 556   // 0x22c

    private var manager: IOHIDManager!
    private var onReport: (R1Report) -> Void
    var onConnectionChange: ((Bool) -> Void)?
    private(set) var isConnected = false {
        didSet {
            if isConnected != oldValue {
                onConnectionChange?(isConnected)
            }
        }
    }

    // Per-device report buffers for IOHIDDeviceRegisterInputReportCallback
    private let reportBufferLength = 64
    private var deviceBuffers: [IOHIDDevice: UnsafeMutablePointer<UInt8>] = [:]

    // Media key interception: suppress volume events caused by camera button
    private var eventTap: CFMachPort?
    // Accessed from HID report callback and event tap callback, both scheduled on the main run loop.
    private var suppressMediaKeyUntil: Date = .distantPast
    private let suppressWindow: TimeInterval = 0.1  // 100ms window after camera report

    init(onReport: @escaping (R1Report) -> Void) {
        self.onReport = onReport
    }

    deinit {
        stop()
    }

    func start() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

        let matching: NSDictionary = [
            kIOHIDVendorIDKey: vendorID,
            kIOHIDProductIDKey: productID
        ]
        IOHIDManagerSetDeviceMatching(manager, matching)

        let ctx = Unmanaged.passUnretained(self).toOpaque()

        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, result, sender, device in
            guard let ctx else { return }
            let this = Unmanaged<R1HIDManager>.fromOpaque(ctx).takeUnretainedValue()
            print("[R1Remote] Device connected")
            this.isConnected = true
            this.registerReportCallback(for: device)
        }, ctx)

        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, result, sender, device in
            guard let ctx else { return }
            let this = Unmanaged<R1HIDManager>.fromOpaque(ctx).takeUnretainedValue()
            print("[R1Remote] Device disconnected")
            this.isConnected = false
            this.deviceBuffers[device]?.deallocate()
            this.deviceBuffers.removeValue(forKey: device)
        }, ctx)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if result != kIOReturnSuccess {
            print("[R1Remote] Failed to open HID manager: \(result)")
            print("[R1Remote] Grant Input Monitoring in System Settings > Privacy & Security")
        } else {
            print("[R1Remote] HID manager started, waiting for R1 ring...")
        }

        installMediaKeyTap()
    }

    private func registerReportCallback(for device: IOHIDDevice) {
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: reportBufferLength)
        deviceBuffers[device] = buffer
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(
            device,
            buffer,
            reportBufferLength,
            { ctx, result, sender, type, reportID, report, reportLength in
                guard let ctx else { return }
                let this = Unmanaged<R1HIDManager>.fromOpaque(ctx).takeUnretainedValue()
                dispatchPrecondition(condition: .onQueue(.main))
                let bytes = Array(UnsafeBufferPointer(start: report, count: reportLength))
                let r = R1Report(reportID: reportID, data: bytes, timestamp: Date())

                // Flag camera reports so the event tap can suppress the OS volume event
                if r.isReportID4, let code = r.cameraCode, code != 0x00 {
                    this.suppressMediaKeyUntil = Date().addingTimeInterval(this.suppressWindow)
                }

                this.onReport(r)
            },
            ctx
        )
        print("[R1Remote] Registered input report callback for device")
    }

    // MARK: - Media Key Event Tap

    private func installMediaKeyTap() {
        // NX_SYSDEFINED events with subtype 8 are media key events on macOS
        let eventMask: CGEventMask = 1 << 14  // NSEvent.EventType.systemDefined (14)
        let ctx = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { proxy, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let this = Unmanaged<R1HIDManager>.fromOpaque(refcon).takeUnretainedValue()

                // Re-enable tap if macOS disabled it
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = this.eventTap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                }

                // Check if we're in the suppression window
                guard Date() < this.suppressMediaKeyUntil else {
                    return Unmanaged.passUnretained(event)
                }

                // Media key events are NX_SYSDEFINED (type 14) with subtype 8
                // The key code is in bits 16-31 of data1
                // 0 = volume up, 1 = volume down, 7 = mute (NX_KEYTYPE values)
                let nsEvent = NSEvent(cgEvent: event)
                guard let nsEvent, nsEvent.subtype.rawValue == 8 else {
                    return Unmanaged.passUnretained(event)
                }

                let keyCode = (nsEvent.data1 & 0xFFFF0000) >> 16
                // NX_KEYTYPE_SOUND_UP = 0, NX_KEYTYPE_SOUND_DOWN = 1
                if keyCode == 0 || keyCode == 1 {
                    print("[R1Remote] Suppressed media key \(keyCode) (camera button override)")
                    return nil  // swallow the event
                }

                return Unmanaged.passUnretained(event)
            },
            userInfo: ctx
        ) else {
            print("[R1Remote] Failed to create event tap — grant Accessibility in System Settings > Privacy & Security")
            return
        }

        eventTap = tap
        let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        print("[R1Remote] Media key event tap installed")
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            eventTap = nil
        }
        for buffer in deviceBuffers.values {
            buffer.deallocate()
        }
        deviceBuffers.removeAll()
        guard manager != nil else { return }
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = nil
    }
}
