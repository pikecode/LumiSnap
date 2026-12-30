import Foundation
import AppKit
import ApplicationServices
import LumiSnapCore

/// Unified passive `.listenOnly` `CGEventTap` monitor powering:
/// 1. Drag-to-edge snapping + frosted-glass drop preview
/// 2. Drag + modifier key Custom Layout Grid overlay & drop snapping
/// 3. Modifier-key arbitrary-position window Move & 9-zone Resize (including background windows)
///    with seamless edge-snap preview integration while moving
@MainActor
public final class DragSnapMonitor {
    public static let shared = DragSnapMonitor()

    public private(set) var isRunning = false

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var permissionPollTimer: Timer?

    // Standard titlebar drag-snap state
    private var mouseDownPoint: CGPoint?
    private var candidateWindow: ManagedWindow?
    private var initialWindowFrame: CGRect?
    private var isConfirmedWindowDrag = false
    private var dragCheckExhausted = false
    private var lastFrameCheckTime: TimeInterval = 0
    private var dragStartTime: TimeInterval = 0
    private var isCancelled = false
    private var edgeState = DragSnapState()
    private var activeCustomHit: CustomLayoutHitTester.HitResult?

    // Modifier-key arbitrary Move / Resize state (Module 6)
    private enum ModifierMode {
        case none
        case move
        case resize(ResizeAnchor)
    }

    private var modifierMode: ModifierMode = .none
    private var modifierAnchorCursor: CGPoint?
    private var modifierTargetWindow: ManagedWindow?
    private var modifierInitialFrame: CGRect?
    private var modifierRestoreEnhancedUI = false
    private var modifierEngaged = false
    private var lastModifierApplyTime: TimeInterval = 0
    private var isLeftMouseDown = false
    private var latestFlags: CGEventFlags = []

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
        endModifierSession(commitSnap: false)
        resetDragSession()
        SnapPreviewOverlay.shared.hideAll(animated: false)
    }

    // MARK: - Event Tap Lifecycle

    private func installEventTap() {
        tearDownEventTap()

        let mask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue) |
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
            let flags = event.flags
            let keyCode = (type == .keyDown) ? event.getIntegerValueField(.keyboardEventKeycode) : -1

            DispatchQueue.main.async {
                monitor.handleEvent(type: type, location: location, flags: flags, keyCode: keyCode)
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

    // MARK: - Event Dispatch

    private func handleEvent(type: CGEventType, location: CGPoint, flags: CGEventFlags, keyCode: Int64) {
        latestFlags = flags

        switch type {
        case .flagsChanged:
            handleFlagsChanged(flags: flags, location: location)

        case .mouseMoved:
            handleModifierCursorMoved(at: location, flags: flags)

        case .leftMouseDown:
            isLeftMouseDown = true
            // Check if a modifier move/resize chord is active on mouseDown
            if tryBeginModifierSession(at: location, flags: flags, fromMouseDown: true) {
                return
            }
            handleStandardMouseDown(at: location)

        case .leftMouseDragged:
            if isModifierSessionActive {
                handleModifierCursorMoved(at: location, flags: flags)
            } else {
                handleStandardMouseDragged(at: location, flags: flags)
            }

        case .leftMouseUp:
            // Recheck the release point, including a final move skipped by the modifier throttle.
            if edgeState.match != nil || edgeState.deadline != nil {
                updateStandardEdgeSnapPreview(cursorQuartz: location)
            }
            isLeftMouseDown = false
            if isModifierSessionActive {
                endModifierSession(commitSnap: true)
            } else {
                handleStandardMouseUp()
            }

        case .keyDown:
            // Any non-modifier key press cancels pending modifier drag (so shortcuts like ⌃⌥← never drift)
            if isModifierSessionActive {
                if !modifierEngaged || keyCode == 0x35 {
                    endModifierSession(commitSnap: false)
                }
            }
            if keyCode == 0x35 && (isConfirmedWindowDrag || edgeState.match != nil || activeCustomHit != nil) {
                isCancelled = true
                edgeState = DragSnapState()
                activeCustomHit = nil
                SnapPreviewOverlay.shared.hideAll(animated: true)
            }

        default:
            break
        }
    }

    // MARK: - Modifier Move & Resize (Module 6)

    private var isModifierSessionActive: Bool {
        if case .none = modifierMode { return false }
        return true
    }

    private func desiredModifierMode(for flags: CGEventFlags) -> ModifierMode {
        let settings = AppSettingsStore.shared
        // Check resize first (typically has more modifiers like ⌃⌥⇧ than move's ⌃⌥)
        if settings.modifierResizeEnabled && settings.modifierResizePreset.matchesExactly(flags) {
            return .resize(.bottomRight)
        }
        if settings.modifierMoveEnabled && settings.modifierMovePreset.matchesExactly(flags) {
            return .move
        }
        return .none
    }

    private func handleFlagsChanged(flags: CGEventFlags, location: CGPoint) {
        // If user is mid-standard window drag, dynamically show/hide custom layout grid on modifier toggle!
        if isConfirmedWindowDrag && !isCancelled {
            updateDragOverlays(cursorQuartz: location, flags: flags)
            return
        }

        let desired = desiredModifierMode(for: flags)
        let settings = AppSettingsStore.shared

        switch desired {
        case .none:
            if isModifierSessionActive {
                endModifierSession(commitSnap: true)
            }
        case .move, .resize:
            if settings.modifierDragRequiresMouseDown && !isLeftMouseDown {
                if isModifierSessionActive {
                    endModifierSession(commitSnap: false)
                }
                return
            }
            // Mode changed (e.g. user pressed or released ⇧ to toggle between Move and Resize)
            if !sameKind(desired, modifierMode) {
                if isModifierSessionActive {
                    endModifierSession(commitSnap: false)
                }
                _ = tryBeginModifierSession(at: location, flags: flags, fromMouseDown: false)
            }
        }
    }

    @discardableResult
    private func tryBeginModifierSession(at location: CGPoint, flags: CGEventFlags, fromMouseDown: Bool) -> Bool {
        let settings = AppSettingsStore.shared
        let desired = desiredModifierMode(for: flags)
        guard case .none = desired else {
            if settings.modifierDragRequiresMouseDown && !fromMouseDown && !isLeftMouseDown {
                return false
            }
            // Record anchor; defer AX lookup until cursor moves >= 8pt (dead-zone protects ⌃⌥ shortcuts!)
            modifierMode = desired
            modifierAnchorCursor = location
            modifierTargetWindow = nil
            modifierInitialFrame = nil
            modifierEngaged = false
            return true
        }
        return false
    }

    private func handleModifierCursorMoved(at location: CGPoint, flags: CGEventFlags) {
        let settings = AppSettingsStore.shared
        let desired = desiredModifierMode(for: flags)
        if case .none = desired {
            if isModifierSessionActive {
                endModifierSession(commitSnap: true)
            }
            return
        }
        if settings.modifierDragRequiresMouseDown && !isLeftMouseDown {
            return
        }

        if !isModifierSessionActive {
            _ = tryBeginModifierSession(at: location, flags: flags, fromMouseDown: false)
        }

        guard let anchor = modifierAnchorCursor else { return }

        // Dead-zone (8pt) ensures pressing ⌃⌥← / ⌃⌥↩ hotkeys never accidentally shifts a window
        if !modifierEngaged {
            let dist = hypot(location.x - anchor.x, location.y - anchor.y)
            guard dist >= 8 else { return }

            guard let window = AccessibilityWindowManager.shared.windowAtQuartzPoint(anchor)
                ?? AccessibilityWindowManager.shared.frontmostEligibleWindow() else {
                endModifierSession(commitSnap: false)
                return
            }

            if case .resize = modifierMode {
                guard window.isResizable else {
                    endModifierSession(commitSnap: false)
                    return
                }
                let anchorZone = ModifierDragGeometry.resizeAnchor(forQuartzPoint: anchor, in: window.quartzFrame)
                modifierMode = .resize(anchorZone)
            }

            modifierTargetWindow = window
            modifierInitialFrame = window.quartzFrame
            modifierAnchorCursor = location
            modifierRestoreEnhancedUI = AccessibilityWindowManager.shared.beginInteractiveSession(for: window)
            modifierEngaged = true
            return
        }

        // Engaged interactive 60Hz update
        let now = ProcessInfo.processInfo.systemUptime
        guard (now - lastModifierApplyTime) >= 0.014 else { return }
        lastModifierApplyTime = now

        guard let window = modifierTargetWindow,
              let initFrame = modifierInitialFrame else { return }

        let delta = CGPoint(x: location.x - anchor.x, y: location.y - anchor.y)
        switch modifierMode {
        case .move:
            let nextFrame = ModifierDragGeometry.movedFrame(initial: initFrame, delta: delta)
            AccessibilityWindowManager.shared.applyLiveInteractiveFrame(nextFrame, to: window, positionOnly: true)
            // Seamless linkage with edge-snap + frosted-glass preview while modifier-moving!
            if settings.dragSnapEnabled {
                updateStandardEdgeSnapPreview(cursorQuartz: location)
            }

        case .resize(let resizeAnchor):
            let nextFrame = ModifierDragGeometry.resizedFrame(initial: initFrame, delta: delta, anchor: resizeAnchor)
            AccessibilityWindowManager.shared.applyLiveInteractiveFrame(nextFrame, to: window, positionOnly: false)

        case .none:
            break
        }
    }

    private func endModifierSession(commitSnap: Bool) {
        let wasEngaged = modifierEngaged
        let window = modifierTargetWindow
        let originalFrame = modifierInitialFrame
        let restoreEnhanced = modifierRestoreEnhancedUI
        let pendingMatch = edgeState.match

        modifierMode = .none
        modifierAnchorCursor = nil
        modifierTargetWindow = nil
        modifierInitialFrame = nil
        modifierRestoreEnhancedUI = false
        modifierEngaged = false
        edgeState = DragSnapState()

        SnapPreviewOverlay.shared.hideAll(animated: false)

        if let window {
            AccessibilityWindowManager.shared.endInteractiveSession(for: window, restoreEnhancedUI: restoreEnhanced)
        }

        if commitSnap && wasEngaged, let window, let match = pendingMatch {
            let result = AccessibilityWindowManager.shared.performAction(
                match.action,
                on: window,
                targetDisplayID: match.displayID,
                preRecordedOriginalFrame: originalFrame,
                allowCycling: false
            )
            if case .snapped(let action, _) = result, AppSettingsStore.shared.showHUDFeedback {
                FloatingHUDToast.show(action.title, icon: action.symbolName, duration: 1.0)
            }
        }
    }

    private func sameKind(_ lhs: ModifierMode, _ rhs: ModifierMode) -> Bool {
        switch (lhs, rhs) {
        case (.none, .none), (.move, .move), (.resize, .resize): return true
        default: return false
        }
    }

    // MARK: - Standard Window Drag-to-Edge & Custom Grid Drop

    private func handleStandardMouseDown(at location: CGPoint) {
        guard AppSettingsStore.shared.dragSnapEnabled else { return }
        resetDragSession()
        mouseDownPoint = location
        dragStartTime = ProcessInfo.processInfo.systemUptime
        if let win = AccessibilityWindowManager.shared.frontmostEligibleWindow() {
            candidateWindow = win
            initialWindowFrame = win.quartzFrame
        }
    }

    private func handleStandardMouseDragged(at location: CGPoint, flags: CGEventFlags) {
        guard AppSettingsStore.shared.dragSnapEnabled,
              !isCancelled,
              let downPt = mouseDownPoint else { return }

        if !isConfirmedWindowDrag {
            guard !dragCheckExhausted else { return }

            let dist = hypot(location.x - downPt.x, location.y - downPt.y)
            guard dist >= 6 else { return }

            let now = ProcessInfo.processInfo.systemUptime
            guard (now - lastFrameCheckTime) >= 0.035 else { return }
            lastFrameCheckTime = now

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

            if dw > 2 || dh > 2 {
                dragCheckExhausted = true
                return
            }

            if dx >= 4 || dy >= 4 {
                isConfirmedWindowDrag = true
            } else if (now - dragStartTime) > 0.45 {
                dragCheckExhausted = true
                return
            } else {
                return
            }
        }

        updateDragOverlays(cursorQuartz: location, flags: flags)
    }

    private func updateDragOverlays(cursorQuartz: CGPoint, flags: CGEventFlags) {
        let settings = AppSettingsStore.shared
        let displays = AccessibilityWindowManager.shared.currentDisplays()
        guard !displays.isEmpty else { return }
        let primaryH = LayoutGeometry.primaryDisplayHeight(from: displays)

        // Check Custom Layout Grid trigger modifier (Module 4)
        if settings.customGridModifier.matches(cgFlags: flags),
           let template = settings.activeCustomLayout,
           let display = LayoutGeometry.display(containingQuartzPoint: cursorQuartz, in: displays) {
            edgeState = DragSnapState()
            let hit = CustomLayoutHitTester.hitTest(
                cursorQuartz: cursorQuartz,
                displays: displays,
                template: template,
                gaps: settings.gapConfiguration
            )
            activeCustomHit = hit
            SnapPreviewOverlay.shared.showCustomGrid(
                template: template,
                hoveredZoneID: hit?.zone.id,
                on: display,
                primaryHeight: primaryH,
                gaps: settings.gapConfiguration
            )
            return
        }

        // Otherwise switch back to standard edge-snap preview
        if activeCustomHit != nil || SnapPreviewOverlay.shared.isGridVisible {
            activeCustomHit = nil
            SnapPreviewOverlay.shared.hideCustomGrid(animated: false)
        }
        updateStandardEdgeSnapPreview(cursorQuartz: cursorQuartz)
    }

    private func updateStandardEdgeSnapPreview(cursorQuartz: CGPoint) {
        let displays = AccessibilityWindowManager.shared.currentDisplays()
        guard !displays.isEmpty, AppSettingsStore.shared.dragSnapEnabled else {
            edgeState = DragSnapState()
            SnapPreviewOverlay.shared.hide(animated: false)
            return
        }
        let primaryH = LayoutGeometry.primaryDisplayHeight(from: displays)
        let settings = AppSettingsStore.shared

        let detector = SnapZoneDetector(bottomEdgeMode: settings.bottomEdgeMode)
        let previous = edgeState
        let now = ProcessInfo.processInfo.systemUptime
        edgeState.update(at: cursorQuartz, displays: displays, detector: detector, now: now)
        if let deadline = edgeState.deadline, deadline != previous.deadline {
            // A stationary cursor generates no further drag events. A changed deadline invalidates this callback.
            DispatchQueue.main.asyncAfter(deadline: .now() + (deadline - now)) { [weak self] in
                guard let self, self.edgeState.deadline == deadline,
                      AppSettingsStore.shared.dragSnapEnabled,
                      let point = CGEvent(source: nil)?.location else { return }
                self.updateStandardEdgeSnapPreview(cursorQuartz: point)
            }
        }

        let match = edgeState.match
        if match != previous.match {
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

    private func handleStandardMouseUp() {
        let shouldSnap = isConfirmedWindowDrag && !isCancelled
        let pendingMatch = edgeState.match
        let pendingCustom = activeCustomHit
        let draggedWindow = candidateWindow
        let originalFrame = initialWindowFrame

        SnapPreviewOverlay.shared.hideAll(animated: false)
        resetDragSession()

        guard shouldSnap, let window = draggedWindow else { return }

        if let customHit = pendingCustom {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.018) {
                let result = AccessibilityWindowManager.shared.performCustomSnap(
                    normalizedRect: customHit.zone.normalizedRect,
                    label: customHit.zone.name,
                    on: window,
                    targetDisplayID: customHit.displayID,
                    preRecordedOriginalFrame: originalFrame
                )
                if case .snappedCustom(let name, _) = result, AppSettingsStore.shared.showHUDFeedback {
                    FloatingHUDToast.show(name, icon: "square.grid.3x2.fill", duration: 1.1)
                }
            }
            return
        }

        if let match = pendingMatch {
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
        edgeState = DragSnapState()
        activeCustomHit = nil
    }
}
