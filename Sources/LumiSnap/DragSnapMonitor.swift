import Foundation
import AppKit
import ApplicationServices
import LumiSnapCore

/// Monitors system-wide window drags via a passive `.listenOnly` `CGEventTap` and triggers
/// frosted-glass drop previews + automatic edge/corner snapping on mouse release.
///
/// Key safeguards:
/// - Confirms actual window `AXPosition` movement (with constant `AXSize`) before activating,
///   so text selection, scrolling, sliders, or manual border resizing NEVER falsely snap.
/// - ESC cancels the pending snap cleanly.
/// - Auto-recovers if macOS disables the tap or if Accessibility permission is granted after launch.
@MainActor
public final class DragSnapMonitor {
    public static let shared = DragSnapMonitor()

    public private(set) var isRunning = false

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var permissionPollTimer: Timer?

    // Active drag session state
    private var mouseDownPoint: CGPoint?
    private var candidateWindow: ManagedWindow?
    private var initialWindowFrame: CGRect?
    private var isConfirmedWindowDrag = false
    private var dragCheckExhausted = false
    private var lastFrameCheckTime: TimeInterval = 0
    private var dragStartTime: TimeInterval = 0
    private var isCancelled = false
    private var activeMatch: SnapZoneMatch?

    private init() {}

    public func start() {
        guard !isRunning else { return }

        guard PermissionManager.hasAccessibilityPermission else {
            startPermissionPolling()
            return
        }

        stopPermissionPolling()
        installEventTap()
    }

    public func stop() {
        stopPermissionPolling()
        tearDownEventTap()
        resetDragSession()
    }

    // MARK: - Event Tap Lifecycle

    private func installEventTap() {
        tearDownEventTap()

        let mask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.keyDown.rawValue)

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, userInfo -> Unmanaged<CGEvent>? in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<DragSnapMonitor>.fromOpaque(userInfo).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                DispatchQueue.main.async {
                    monitor.reEnableTapIfNeeded()
                }
                return Unmanaged.passUnretained(event)
            }

            let location = event.location
            let keyCode = (type == .keyDown) ? event.getIntegerValueField(.keyboardEventKeycode) : -1

            DispatchQueue.main.async {
                monitor.handleEvent(type: type, location: location, keyCode: keyCode)
            }
            return Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: selfPtr
        ) else {
            // Permission may have just been revoked; fall back to gentle polling
            startPermissionPolling()
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        isRunning = true
    }

    private func reEnableTapIfNeeded() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        } else if PermissionManager.hasAccessibilityPermission {
            installEventTap()
        }
    }

    private func tearDownEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        isRunning = false
    }

    private func startPermissionPolling() {
        guard permissionPollTimer == nil else { return }
        permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if PermissionManager.hasAccessibilityPermission {
                    self.stopPermissionPolling()
                    self.installEventTap()
                    NotificationCenter.default.post(name: PermissionManager.statusDidChangeNotification, object: nil)
                }
            }
        }
    }

    private func stopPermissionPolling() {
        permissionPollTimer?.invalidate()
        permissionPollTimer = nil
    }

    // MARK: - Event Handling

    private func handleEvent(type: CGEventType, location: CGPoint, keyCode: Int64) {
        let settings = AppSettingsStore.shared
        guard settings.dragSnapEnabled else {
            if activeMatch != nil || isConfirmedWindowDrag {
                resetDragSession()
            }
            return
        }

        switch type {
        case .leftMouseDown:
            resetDragSession()
            mouseDownPoint = location
            dragStartTime = ProcessInfo.processInfo.systemUptime
            if let win = AccessibilityWindowManager.shared.frontmostEligibleWindow() {
                candidateWindow = win
                initialWindowFrame = win.quartzFrame
            }

        case .leftMouseDragged:
            handleMouseDragged(at: location)

        case .leftMouseUp:
            handleMouseUp()

        case .keyDown:
            // ESC cancels active preview without snapping on release
            if keyCode == 0x35 && (isConfirmedWindowDrag || activeMatch != nil) {
                isCancelled = true
                activeMatch = nil
                SnapPreviewOverlay.shared.hide(animated: true)
            }

        default:
            break
        }
    }

    private func handleMouseDragged(at location: CGPoint) {
        guard !isCancelled, let downPt = mouseDownPoint else { return }

        if !isConfirmedWindowDrag {
            guard !dragCheckExhausted else { return }

            let dist = hypot(location.x - downPt.x, location.y - downPt.y)
            guard dist >= 6 else { return }

            let now = ProcessInfo.processInfo.systemUptime
            // Throttle AX polling while confirming drag initiation
            guard (now - lastFrameCheckTime) >= 0.035 else { return }
            lastFrameCheckTime = now

            // If user clicked a background window, it may have just become frontmost after mouseDown
            if let freshFront = AccessibilityWindowManager.shared.frontmostEligibleWindow() {
                if candidateWindow == nil || candidateWindow?.windowKey != freshFront.windowKey {
                    candidateWindow = freshFront
                    initialWindowFrame = freshFront.quartzFrame
                    return
                }
            }

            guard let win = candidateWindow,
                  let initFrame = initialWindowFrame,
                  let liveFrame = AccessibilityWindowManager.shared.readQuartzFrame(of: win.windowElement) else {
                if (now - dragStartTime) > 0.35 {
                    dragCheckExhausted = true
                }
                return
            }

            let dx = abs(liveFrame.origin.x - initFrame.origin.x)
            let dy = abs(liveFrame.origin.y - initFrame.origin.y)
            let dw = abs(liveFrame.size.width - initFrame.size.width)
            let dh = abs(liveFrame.size.height - initFrame.size.height)

            // If size changed, user is resizing the window border — never snap
            if dw > 2 || dh > 2 {
                dragCheckExhausted = true
                return
            }

            if dx >= 4 || dy >= 4 {
                isConfirmedWindowDrag = true
            } else if (now - dragStartTime) > 0.45 {
                // Dragging inside content (text selection / scrollbar / canvas) without moving window
                dragCheckExhausted = true
                return
            } else {
                return
            }
        }

        // Confirmed window move drag: run pure hot-zone detection
        let displays = AccessibilityWindowManager.shared.currentDisplays()
        guard !displays.isEmpty else { return }
        let primaryH = LayoutGeometry.primaryDisplayHeight(from: displays)
        let settings = AppSettingsStore.shared

        let detector = SnapZoneDetector(bottomEdgeMode: settings.bottomEdgeMode)
        let match = detector.detect(cursorQuartz: location, displays: displays, currentMatch: activeMatch)

        if match != activeMatch {
            activeMatch = match
            if let match,
               let targetDisplay = displays.first(where: { $0.id == match.displayID }) {
                if settings.showSnapPreview {
                    let targetRect = LayoutGeometry.targetQuartzRect(
                        for: match.normalizedRect,
                        in: targetDisplay,
                        primaryHeight: primaryH,
                        gaps: settings.gapConfiguration,
                        isMaximizeAction: match.action == .maximize
                    )
                    SnapPreviewOverlay.shared.show(
                        quartzFrame: targetRect,
                        action: match.action,
                        primaryHeight: primaryH
                    )
                }
            } else {
                SnapPreviewOverlay.shared.hide(animated: true)
            }
        }
    }

    private func handleMouseUp() {
        let shouldSnap = isConfirmedWindowDrag && !isCancelled
        let pendingMatch = activeMatch
        let draggedWindow = candidateWindow
        let originalFrame = initialWindowFrame

        SnapPreviewOverlay.shared.hide(animated: false)
        resetDragSession()

        guard shouldSnap,
              let match = pendingMatch,
              let window = draggedWindow else {
            return
        }

        // Short delay (18ms) lets macOS WindowServer conclude its native drag loop
        // so our AX frame update isn't overwritten by the final drag-release frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.018) {
            let result = AccessibilityWindowManager.shared.performAction(
                match.action,
                on: window,
                targetDisplayID: match.displayID,
                preRecordedOriginalFrame: originalFrame,
                allowCycling: false
            )
            if case .snapped(let action, _) = result, AppSettingsStore.shared.showHUDFeedback {
                FloatingHUDToast.show(action.title, icon: action.symbolName, duration: 1.1)
            }
        }
    }

    private func resetDragSession() {
        mouseDownPoint = nil
        candidateWindow = nil
        initialWindowFrame = nil
        isConfirmedWindowDrag = false
        dragCheckExhausted = false
        lastFrameCheckTime = 0
        dragStartTime = 0
        isCancelled = false
        activeMatch = nil
    }
}
