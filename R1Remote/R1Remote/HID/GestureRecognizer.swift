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

    // Report ID 4 state machine: distinguish camera click from long left/right
    // 0x01 = camera click OR long right repeat, 0x02 = long left repeat, 0x08 = camera long press
    private var code01Count = 0
    private var code02Count = 0
    private var cameraClickTimer: DispatchWorkItem?
    private let cameraClickWindow: TimeInterval = 0.40

    // Repeat detection: consecutive same-direction swipes = long hold
    private var repeatDirection: R1Gesture?
    private var repeatCount = 0
    private var lastSwipeTime: Date?
    private let repeatWindow: TimeInterval = 0.25  // max gap between repeated swipes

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

    // MARK: - Camera / Long Left / Long Right (Report ID 4)
    //
    // Report ID 4 codes observed from hardware:
    //   0x01 = camera short press (single pair) OR long right hold (repeated)
    //   0x02 = long left hold (repeated)
    //   0x08 = camera long press (single pair)
    //   0x00 = release
    //
    // To distinguish camera click from long right: buffer the first 0x01,
    // wait briefly. If more 0x01s arrive, it's long right. If not, camera click.

    private func handleCamera(_ report: R1Report) {
        guard let code = report.cameraCode else { return }
        switch code {
        case 0x01:
            code01Count += 1
            if code01Count == 1 {
                // First 0x01 — start a timer to see if more follow
                let timer = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.cameraClickTimer = nil
                    if self.code01Count == 1 {
                        // No repeats came — this was a camera click
                        self.emit(.cameraClick)
                    }
                    self.code01Count = 0
                }
                cameraClickTimer = timer
                DispatchQueue.main.asyncAfter(deadline: .now() + cameraClickWindow, execute: timer)
            } else {
                // Repeated 0x01 = long right
                cameraClickTimer?.cancel()
                cameraClickTimer = nil
                emit(.longRight)
            }
        case 0x02:
            code02Count += 1
            emit(.longLeft)
        case 0x08:
            // Camera long press — cancel any pending click timer
            cameraClickTimer?.cancel()
            cameraClickTimer = nil
            code01Count = 0
            emit(.cameraLongPress)
        case 0x00:
            // Release — reset long left counter only (code01Count managed by timer)
            code02Count = 0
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
            resetRepeatState()
            handleOkClick()
            return
        }

        // Reset OK state since this is a swipe, not a click
        resetOkState()

        // Determine the raw short gesture
        let gesture: R1Gesture
        if absDy > absDx {
            if reportCount >= longReportThreshold {
                // Vertical long holds send many reports in a single touch — use report count
                gesture = dy > 0 ? .longUp : .longDown
                resetRepeatState()
                emit(gesture)
                return
            }
            gesture = dy > 0 ? .swipeUp : .swipeDown
        } else {
            gesture = dx > 0 ? .swipeLeft : .swipeRight
        }

        // Repeat detection: the ring sends rapid identical short swipes for horizontal holds
        let now = Date()
        if gesture == repeatDirection,
           let last = lastSwipeTime,
           now.timeIntervalSince(last) < repeatWindow {
            repeatCount += 1
            lastSwipeTime = now
            // Second+ repeat in same direction = long variant
            if let longGesture = longVariant(of: gesture) {
                emit(longGesture)
            } else {
                emit(gesture)
            }
        } else {
            // First swipe or direction changed — emit as short
            repeatDirection = gesture
            repeatCount = 1
            lastSwipeTime = now
            emit(gesture)
        }
    }

    private func longVariant(of gesture: R1Gesture) -> R1Gesture? {
        switch gesture {
        case .swipeUp:    return .longUp
        case .swipeDown:  return .longDown
        case .swipeLeft:  return .longLeft
        case .swipeRight: return .longRight
        default:          return nil
        }
    }

    private func resetRepeatState() {
        repeatDirection = nil
        repeatCount = 0
        lastSwipeTime = nil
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
