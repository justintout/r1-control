import Foundation

class GestureRecognizer {
    private let onGesture: (R1Gesture) -> Void
    private(set) var lastGesture: R1Gesture?

    // State for report ID 2 (digitizer) gesture recognition
    private var touchActive = false
    private var firstX: UInt16 = 0
    private var firstY: UInt16 = 0
    private var lastX: UInt16 = 0
    private var lastY: UInt16 = 0
    private var reportCount = 0
    private var touchStart: Date?

    // OK click state machine for double-click and long-press detection
    private var okClickTimer: DispatchWorkItem?
    private var okToggleCount = 0
    private var okToggleStart: Date?

    // Debounce: ignore gestures within this interval of last
    private var lastGestureTime: Date?
    private let debounceInterval: TimeInterval = 0.15

    // Center coordinate from the protocol analysis
    private let center: UInt16 = 0x03FE  // 1022

    // Thresholds
    private let swipeThreshold: Int16 = 50   // minimum delta to count as swipe vs OK click
    private let longReportThreshold = 15     // reports above this = long press vs short swipe
    private let okLongPressToggles = 6       // rapid toggles at center = OK long press
    private let okDoubleClickWindow: TimeInterval = 0.30

    init(onGesture: @escaping (R1Gesture) -> Void) {
        self.onGesture = onGesture
    }

    func feed(_ report: R1Report) {
        let hex = report.data.map { String(format: "%02x", $0) }.joined(separator: " ")
        print("[R1Debug] reportID=\(report.reportID) len=\(report.data.count) data=[\(hex)]")
        if report.isReportID4 {
            handleCamera(report)
        } else if report.isReportID2 {
            handleDigitizer(report)
        } else {
            print("[R1Debug] Unhandled report ID \(report.reportID)")
        }
    }

    // MARK: - Camera (Report ID 4)

    private func handleCamera(_ report: R1Report) {
        guard let code = report.cameraCode else { return }
        switch code {
        case 0x01:
            emit(.cameraClick)
        case 0x08:
            emit(.cameraLongPress)
        case 0x00:
            break  // release event
        default:
            break
        }
    }

    // MARK: - Digitizer (Report ID 2)

    private func handleDigitizer(_ report: R1Report) {
        guard let x = report.xCoord, let y = report.yCoord else { return }

        if report.tipDown {
            if !touchActive {
                // New touch sequence
                touchActive = true
                firstX = x
                firstY = y
                reportCount = 0
                touchStart = Date()
            }
            lastX = x
            lastY = y
            reportCount += 1

            // Track rapid toggles at center for OK long press detection
            let isAtCenter = abs(Int16(bitPattern: x &- center)) < swipeThreshold &&
                             abs(Int16(bitPattern: y &- center)) < swipeThreshold
            if isAtCenter {
                okToggleCount += 1
                if okToggleCount == 1 {
                    okToggleStart = Date()
                }
                if okToggleCount >= okLongPressToggles {
                    // Rapid toggling at center = OK long press
                    touchActive = false
                    okClickTimer?.cancel()
                    okClickTimer = nil
                    okToggleCount = 0
                    okToggleStart = nil
                    emit(.okLongPress)
                }
            }
        } else if report.tipUp && touchActive {
            touchActive = false
            classifyGesture()
        }
    }

    private func classifyGesture() {
        let dx = Int16(bitPattern: lastX &- firstX)
        let dy = Int16(bitPattern: lastY &- firstY)
        let absDx = abs(Int(dx))
        let absDy = abs(Int(dy))

        // OK click: touch at center with minimal movement
        if absDx < swipeThreshold && absDy < swipeThreshold {
            handleOkClick()
            return
        }

        // Reset OK state since this is a swipe, not a click
        resetOkState()

        let isLong = reportCount >= longReportThreshold

        // Determine dominant axis
        if absDy > absDx {
            // Vertical
            if dy > 0 {
                emit(isLong ? .longUp : .swipeUp)
            } else {
                emit(isLong ? .longDown : .swipeDown)
            }
        } else {
            // Horizontal
            if dx > 0 {
                emit(isLong ? .longLeft : .swipeLeft)
            } else {
                emit(isLong ? .longRight : .swipeRight)
            }
        }
    }

    // MARK: - OK Click State Machine

    private func handleOkClick() {
        if okClickTimer != nil {
            // Second click within the double-click window
            okClickTimer?.cancel()
            okClickTimer = nil
            okToggleCount = 0
            emit(.okDoubleClick)
        } else {
            // First click — wait to see if a second comes
            let timer = DispatchWorkItem { [weak self] in
                self?.okClickTimer = nil
                self?.okToggleCount = 0
                self?.emit(.okClick)
            }
            okClickTimer = timer
            DispatchQueue.main.asyncAfter(deadline: .now() + okDoubleClickWindow, execute: timer)
        }
    }

    private func resetOkState() {
        okClickTimer?.cancel()
        okClickTimer = nil
        okToggleCount = 0
        okToggleStart = nil
    }

    // MARK: - Emit

    private func emit(_ gesture: R1Gesture) {
        let now = Date()
        if let last = lastGestureTime, now.timeIntervalSince(last) < debounceInterval {
            return
        }
        lastGestureTime = now
        lastGesture = gesture
        print("[R1Remote] Gesture: \(gesture.displayName)")
        onGesture(gesture)
    }
}
