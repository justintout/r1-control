import Foundation
import IOKit
import IOKit.hid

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

    // Pre-allocated report buffer for IOHIDDeviceRegisterInputReportCallback
    private var reportBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    private let reportBufferLength = 64

    init(onReport: @escaping (R1Report) -> Void) {
        self.onReport = onReport
    }

    deinit {
        reportBuffer.deallocate()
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
        }, ctx)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if result != kIOReturnSuccess {
            print("[R1Remote] Failed to open HID manager: \(result)")
            print("[R1Remote] Grant Input Monitoring in System Settings > Privacy & Security")
        } else {
            print("[R1Remote] HID manager started, waiting for R1 ring...")
        }
    }

    private func registerReportCallback(for device: IOHIDDevice) {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(
            device,
            reportBuffer,
            reportBufferLength,
            { ctx, result, sender, type, reportID, report, reportLength in
                guard let ctx else { return }
                let this = Unmanaged<R1HIDManager>.fromOpaque(ctx).takeUnretainedValue()
                let bytes = Array(UnsafeBufferPointer(start: report, count: reportLength))
                let r = R1Report(reportID: reportID, data: bytes, timestamp: Date())
                this.onReport(r)
            },
            ctx
        )
        print("[R1Remote] Registered input report callback for device")
    }

    func stop() {
        guard manager != nil else { return }
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }
}
