import Foundation
import AppKit
import ApplicationServices
import LumiSnapCore

/// Resolved Accessibility window handle with metadata for snapping & history tracking.
public struct ManagedWindow {
    public let appElement: AXUIElement
    public let windowElement: AXUIElement
    public let pid: pid_t
    public let bundleIdentifier: String?
    public let appName: String
    public let windowKey: WindowKey
    public let quartzFrame: CGRect
    public let isResizable: Bool
}

public enum SnapResult: Equatable, Sendable {
    case snapped(action: SnapAction, targetFrame: CGRect)
    case snappedCustom(name: String, targetFrame: CGRect)
    case restored(targetFrame: CGRect)
    case movedDisplay(targetFrame: CGRect)
    case noPermission
    case excludedApp(String)
    case noEligibleWindow
    case nothingToRestore
    case singleDisplayOnly
}

/// High-reliability `AXUIElement` window controller with:
/// - Chrome / VS Code / Electron `AXEnhancedUserInterface` temporary disable/restore workaround
/// - Safe cross-display sizing sequence (Size → Position → Size → Position)
/// - Post-resize minimum window size overflow clamping
/// - Multi-display negative-coordinate support
/// - Pre-snap Undo history & repeated-shortcut ratio cycling
@MainActor
public final class AccessibilityWindowManager {
    public static let shared = AccessibilityWindowManager()

    public let historyStore = WindowHistoryStore()

    private static let ignoredSystemBundleIDs: Set<String> = [
        "com.apple.dock",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.Spotlight",
        "com.apple.systemuiserver",
        "com.apple.WindowManager",
        "com.apple.loginwindow",
        "com.apple.screencaptureui",
        "com.pikecode.LumiSnap"
    ]

    private init() {}

    // MARK: - Display Enumeration

    public func currentDisplays() -> [DisplayDescriptor] {
        NSScreen.screens.compactMap { screen in
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            return DisplayDescriptor(
                id: num.uint32Value,
                frame: screen.frame,
                visibleFrame: screen.visibleFrame
            )
        }
    }

    // MARK: - Public Snap Entry Points

    /// Executes a `SnapAction` on the currently frontmost eligible window.
    @discardableResult
    public func performAction(_ action: SnapAction, promptPermissionIfNeeded: Bool = true) -> SnapResult {
        guard PermissionManager.hasAccessibilityPermission else {
            if promptPermissionIfNeeded {
                PermissionManager.ensureAccessibilityPermissionWithAlert()
            }
            return .noPermission
        }

        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return .noEligibleWindow
        }

        if let bid = frontApp.bundleIdentifier {
            if Self.ignoredSystemBundleIDs.contains(bid) {
                return .noEligibleWindow
            }
            if AppSettingsStore.shared.isExcluded(bundleIdentifier: bid) {
                return .excludedApp(frontApp.localizedName ?? bid)
            }
        }

        guard let window = focusedWindow(for: frontApp) else {
            return .noEligibleWindow
        }

        return performAction(action, on: window)
    }

    /// Executes a `SnapAction` on a specific `ManagedWindow` (also used by DragSnapMonitor).
    @discardableResult
    public func performAction(
        _ action: SnapAction,
        on window: ManagedWindow,
        targetDisplayID: UInt32? = nil,
        preRecordedOriginalFrame: CGRect? = nil,
        allowCycling: Bool = true
    ) -> SnapResult {
        let displays = currentDisplays()
        guard !displays.isEmpty else { return .noEligibleWindow }
        let primaryH = LayoutGeometry.primaryDisplayHeight(from: displays)
        let settings = AppSettingsStore.shared

        // 1. Restore / Undo Snap
        if action == .restore {
            guard let originalFrame = historyStore.popOriginalFrame(for: window.windowKey) else {
                return .nothingToRestore
            }
            let srcDisplay = LayoutGeometry.display(forQuartzWindowRect: window.quartzFrame, in: displays)
            let dstDisplay = LayoutGeometry.display(forQuartzWindowRect: originalFrame, in: displays)
            let isCross = (srcDisplay?.id != dstDisplay?.id)
            let dstVisible = dstDisplay.map { LayoutGeometry.visibleQuartzFrame(for: $0, primaryHeight: primaryH) }
            let applied = applyQuartzFrame(
                originalFrame,
                to: window,
                crossDisplay: isCross,
                clampToVisibleQuartz: dstVisible,
                allowResize: window.isResizable
            )
            return .restored(targetFrame: applied)
        }

        guard let sourceDisplay = LayoutGeometry.display(forQuartzWindowRect: window.quartzFrame, in: displays) else {
            return .noEligibleWindow
        }

        // 2. Multi-Display Move
        if action == .nextDisplay || action == .previousDisplay {
            let step = (action == .nextDisplay) ? 1 : -1
            guard let targetDisplay = LayoutGeometry.adjacentDisplay(from: sourceDisplay, in: displays, step: step) else {
                return .singleDisplayOnly
            }
            historyStore.recordPreSnapIfNeeded(
                for: window.windowKey,
                currentQuartzFrame: preRecordedOriginalFrame ?? window.quartzFrame
            )
            let targetRect = LayoutGeometry.crossDisplayTargetQuartzRect(
                windowQuartzFrame: window.quartzFrame,
                from: sourceDisplay,
                to: targetDisplay,
                primaryHeight: primaryH,
                gaps: settings.gapConfiguration
            )
            let dstVisible = LayoutGeometry.visibleQuartzFrame(for: targetDisplay, primaryHeight: primaryH)
            let applied = applyQuartzFrame(
                targetRect,
                to: window,
                crossDisplay: true,
                clampToVisibleQuartz: dstVisible,
                allowResize: window.isResizable
            )
            historyStore.recordPostSnap(
                for: window.windowKey,
                action: action,
                cycleIndex: 0,
                snappedQuartzFrame: applied
            )
            return .movedDisplay(targetFrame: applied)
        }

        // 3. Standard Snap / Center / Maximize
        let targetDisplay: DisplayDescriptor
        if let requestedID = targetDisplayID,
           let matched = displays.first(where: { $0.id == requestedID }) {
            targetDisplay = matched
        } else {
            targetDisplay = sourceDisplay
        }

        if !window.isResizable && action != .center {
            return .noEligibleWindow
        }

        let cycleIndex = historyStore.nextCycleIndex(
            for: window.windowKey,
            action: action,
            currentQuartzFrame: window.quartzFrame,
            cyclingEnabled: allowCycling && settings.cycleOnRepeatedShortcut
        )

        guard let targetRect = LayoutGeometry.targetQuartzRect(
            for: action,
            cycleIndex: cycleIndex,
            currentWindowQuartzFrame: window.quartzFrame,
            in: targetDisplay,
            primaryHeight: primaryH,
            gaps: settings.gapConfiguration
        ) else {
            return .noEligibleWindow
        }

        historyStore.recordPreSnapIfNeeded(
            for: window.windowKey,
            currentQuartzFrame: preRecordedOriginalFrame ?? window.quartzFrame
        )

        let dstVisible = LayoutGeometry.visibleQuartzFrame(for: targetDisplay, primaryHeight: primaryH)
        let applied = applyQuartzFrame(
            targetRect,
            to: window,
            crossDisplay: sourceDisplay.id != targetDisplay.id,
            clampToVisibleQuartz: dstVisible,
            allowResize: window.isResizable
        )

        historyStore.recordPostSnap(
            for: window.windowKey,
            action: action,
            cycleIndex: cycleIndex,
            snappedQuartzFrame: applied
        )
        return .snapped(action: action, targetFrame: applied)
    }

    /// Snaps the frontmost eligible window (or a specified `ManagedWindow`) to an arbitrary `NormalizedRect`.
    /// Used by custom layout zones, custom drag-grid drop, and workspace orchestration.
    @discardableResult
    public func performCustomSnap(
        normalizedRect: NormalizedRect,
        label: String,
        on explicitWindow: ManagedWindow? = nil,
        targetDisplayID: UInt32? = nil,
        preRecordedOriginalFrame: CGRect? = nil,
        promptPermissionIfNeeded: Bool = true
    ) -> SnapResult {
        guard PermissionManager.hasAccessibilityPermission else {
            if promptPermissionIfNeeded {
                PermissionManager.ensureAccessibilityPermissionWithAlert()
            }
            return .noPermission
        }

        let window: ManagedWindow
        if let explicitWindow {
            window = explicitWindow
        } else {
            guard let frontApp = NSWorkspace.shared.frontmostApplication else { return .noEligibleWindow }
            if let bid = frontApp.bundleIdentifier {
                if Self.ignoredSystemBundleIDs.contains(bid) { return .noEligibleWindow }
                if AppSettingsStore.shared.isExcluded(bundleIdentifier: bid) {
                    return .excludedApp(frontApp.localizedName ?? bid)
                }
            }
            guard let focused = focusedWindow(for: frontApp) else { return .noEligibleWindow }
            window = focused
        }

        guard window.isResizable else { return .noEligibleWindow }

        let displays = currentDisplays()
        guard !displays.isEmpty,
              let sourceDisplay = LayoutGeometry.display(forQuartzWindowRect: window.quartzFrame, in: displays) else {
            return .noEligibleWindow
        }

        let targetDisplay: DisplayDescriptor
        if let reqID = targetDisplayID, let matched = displays.first(where: { $0.id == reqID }) {
            targetDisplay = matched
        } else {
            targetDisplay = sourceDisplay
        }

        let primaryH = LayoutGeometry.primaryDisplayHeight(from: displays)
        let targetRect = LayoutGeometry.targetQuartzRect(
            for: normalizedRect,
            in: targetDisplay,
            primaryHeight: primaryH,
            gaps: AppSettingsStore.shared.gapConfiguration,
            isMaximizeAction: normalizedRect.isFullScreen
        )

        historyStore.recordPreSnapIfNeeded(
            for: window.windowKey,
            currentQuartzFrame: preRecordedOriginalFrame ?? window.quartzFrame
        )

        let dstVisible = LayoutGeometry.visibleQuartzFrame(for: targetDisplay, primaryHeight: primaryH)
        let applied = applyQuartzFrame(
            targetRect,
            to: window,
            crossDisplay: sourceDisplay.id != targetDisplay.id,
            clampToVisibleQuartz: dstVisible,
            allowResize: window.isResizable
        )

        historyStore.recordPostSnap(
            for: window.windowKey,
            action: .maximize,
            cycleIndex: 0,
            snappedQuartzFrame: applied
        )
        return .snappedCustom(name: label, targetFrame: applied)
    }

    // MARK: - Window Inspection & Interactive Move/Resize Helpers

    /// Finds the eligible window directly beneath a Quartz screen point (supports background windows!).
    public func windowAtQuartzPoint(_ point: CGPoint) -> ManagedWindow? {
        guard PermissionManager.hasAccessibilityPermission else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        var hitRef: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &hitRef) == .success,
              let startElement = hitRef else {
            return nil
        }

        // Walk up AXParent chain until we reach the enclosing AXWindow element
        var current: AXUIElement? = startElement
        var foundWindow: AXUIElement?
        for _ in 0..<24 {
            guard let el = current else { break }
            if readStringAttribute(el, kAXRoleAttribute) == (kAXWindowRole as String) {
                foundWindow = el
                break
            }
            var parentObj: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &parentObj) == .success,
                  let p = parentObj,
                  CFGetTypeID(p) == AXUIElementGetTypeID() else {
                break
            }
            current = (p as! AXUIElement)
        }

        guard let winEl = foundWindow else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(winEl, &pid) == .success,
              let app = NSRunningApplication(processIdentifier: pid) else {
            return nil
        }
        if let bid = app.bundleIdentifier {
            if Self.ignoredSystemBundleIDs.contains(bid) || AppSettingsStore.shared.isExcluded(bundleIdentifier: bid) {
                return nil
            }
        }
        let appEl = AXUIElementCreateApplication(pid)
        return buildManagedWindow(appElement: appEl, windowElement: winEl, app: app)
    }

    /// Enumerates all visible, standard, non-minimized eligible windows across running regular apps.
    public func allVisibleEligibleWindows() -> [ManagedWindow] {
        guard PermissionManager.hasAccessibilityPermission else { return [] }
        var results: [ManagedWindow] = []
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isHidden && !$0.isTerminated
        }
        for app in running {
            if let bid = app.bundleIdentifier {
                if Self.ignoredSystemBundleIDs.contains(bid) || AppSettingsStore.shared.isExcluded(bundleIdentifier: bid) {
                    continue
                }
            }
            results.append(contentsOf: visibleEligibleWindows(for: app))
        }
        return results
    }

    /// Returns all visible standard windows for a specific running app.
    public func visibleEligibleWindows(for app: NSRunningApplication) -> [ManagedWindow] {
        let appEl = AXUIElementCreateApplication(app.processIdentifier)
        var windowsObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &windowsObj) == .success,
              let rawArray = windowsObj as? [AXUIElement] else {
            return []
        }
        var out: [ManagedWindow] = []
        for winEl in rawArray {
            if readBoolAttribute(winEl, kAXMinimizedAttribute) == true {
                continue
            }
            if let managed = buildManagedWindow(appElement: appEl, windowElement: winEl, app: app) {
                out.append(managed)
            }
        }
        return out
    }

    /// Temporarily disables `AXEnhancedUserInterface` for smooth interactive modifier dragging.
    /// Returns `true` if the attribute was enabled and needs to be restored on session end.
    public func beginInteractiveSession(for window: ManagedWindow) -> Bool {
        let enhancedAttr = "AXEnhancedUserInterface" as CFString
        let wasEnhanced = (readBoolAttribute(window.appElement, enhancedAttr as String) == true)
        if wasEnhanced {
            AXUIElementSetAttributeValue(window.appElement, enhancedAttr, kCFBooleanFalse)
        }
        return wasEnhanced
    }

    public func endInteractiveSession(for window: ManagedWindow, restoreEnhancedUI: Bool) {
        if restoreEnhancedUI {
            AXUIElementSetAttributeValue(window.appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
    }

    /// Lightweight live position/size update used at ~60Hz during interactive modifier-move/resize.
    public func applyLiveInteractiveFrame(_ frame: CGRect, to window: ManagedWindow, positionOnly: Bool) {
        if positionOnly {
            setPosition(frame.origin, on: window.windowElement)
        } else {
            setPosition(frame.origin, on: window.windowElement)
            if window.isResizable {
                setSize(frame.size, on: window.windowElement)
            }
        }
    }

    /// Returns the frontmost focused eligible window of `app`, or nil if none/ineligible.
    public func focusedWindow(for app: NSRunningApplication) -> ManagedWindow? {
        let pid = app.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)

        var focusedObj: CFTypeRef?
        var err = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedObj)
        if err != .success || focusedObj == nil {
            err = AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &focusedObj)
        }
        guard err == .success, let rawWin = focusedObj, CFGetTypeID(rawWin) == AXUIElementGetTypeID() else {
            return nil
        }
        let winElement = rawWin as! AXUIElement
        return buildManagedWindow(appElement: appElement, windowElement: winElement, app: app)
    }

    /// Returns the currently focused eligible window across the system (used by DragSnapMonitor).
    public func frontmostEligibleWindow() -> ManagedWindow? {
        guard PermissionManager.hasAccessibilityPermission,
              let frontApp = NSWorkspace.shared.frontmostApplication else {
            return nil
        }
        if let bid = frontApp.bundleIdentifier {
            if Self.ignoredSystemBundleIDs.contains(bid) || AppSettingsStore.shared.isExcluded(bundleIdentifier: bid) {
                return nil
            }
        }
        return focusedWindow(for: frontApp)
    }

    /// Reads the live Quartz frame of a window AXUIElement.
    public func readQuartzFrame(of windowElement: AXUIElement) -> CGRect? {
        guard let pos = readPosition(of: windowElement),
              let size = readSize(of: windowElement),
              size.width > 10, size.height > 10 else {
            return nil
        }
        return CGRect(origin: pos, size: size)
    }

    private func buildManagedWindow(
        appElement: AXUIElement,
        windowElement: AXUIElement,
        app: NSRunningApplication
    ) -> ManagedWindow? {
        // Verify role == AXWindow
        guard let role = readStringAttribute(windowElement, kAXRoleAttribute),
              role == (kAXWindowRole as String) else {
            return nil
        }

        // Verify subrole == AXStandardWindow (skips desktop, popovers, sheets, floating panels, dialogs)
        if let subrole = readStringAttribute(windowElement, kAXSubroleAttribute),
           subrole != (kAXStandardWindowSubrole as String) {
            return nil
        }

        // Skip native macOS full-screen space windows
        if readBoolAttribute(windowElement, "AXFullScreen") == true {
            return nil
        }

        // Must be movable
        var posSettable = DarwinBoolean(false)
        AXUIElementIsAttributeSettable(windowElement, kAXPositionAttribute as CFString, &posSettable)
        guard posSettable.boolValue else { return nil }

        var sizeSettable = DarwinBoolean(false)
        AXUIElementIsAttributeSettable(windowElement, kAXSizeAttribute as CFString, &sizeSettable)

        guard let frame = readQuartzFrame(of: windowElement) else {
            return nil
        }

        let title = readStringAttribute(windowElement, kAXTitleAttribute) ?? ""
        let cgWinNum = lookupCGWindowNumber(pid: app.processIdentifier, quartzFrame: frame)
        let key = WindowKey(pid: app.processIdentifier, windowNumber: cgWinNum, fallbackTitle: title)

        return ManagedWindow(
            appElement: appElement,
            windowElement: windowElement,
            pid: app.processIdentifier,
            bundleIdentifier: app.bundleIdentifier,
            appName: app.localizedName ?? app.bundleIdentifier ?? "App",
            windowKey: key,
            quartzFrame: frame,
            isResizable: sizeSettable.boolValue
        )
    }

    // MARK: - Frame Application (Electron + Cross-Display + Min-Size Safe)

    @discardableResult
    private func applyQuartzFrame(
        _ targetFrame: CGRect,
        to window: ManagedWindow,
        crossDisplay: Bool,
        clampToVisibleQuartz: CGRect?,
        allowResize: Bool
    ) -> CGRect {
        let appEl = window.appElement
        let winEl = window.windowElement

        // Electron / Chrome / VS Code / Slack workaround:
        // Temporarily disable AXEnhancedUserInterface while repositioning/resizing to prevent lag & drift.
        let enhancedAttr = "AXEnhancedUserInterface" as CFString
        let wasEnhanced = (readBoolAttribute(appEl, enhancedAttr as String) == true)
        if wasEnhanced {
            AXUIElementSetAttributeValue(appEl, enhancedAttr, kCFBooleanFalse)
        }
        defer {
            if wasEnhanced {
                AXUIElementSetAttributeValue(appEl, enhancedAttr, kCFBooleanTrue)
            }
        }

        if crossDisplay {
            // Step 1 (cross-display): shrink size first if wider/taller than destination target,
            // preventing macOS screen boundary clamping from bouncing the window back to the source display.
            if allowResize {
                let currentSize = readSize(of: winEl) ?? window.quartzFrame.size
                let safeW = min(currentSize.width, targetFrame.width)
                let safeH = min(currentSize.height, targetFrame.height)
                if safeW < currentSize.width - 1 || safeH < currentSize.height - 1 {
                    setSize(CGSize(width: safeW, height: safeH), on: winEl)
                }
            }
            // Step 2: move to destination origin
            setPosition(targetFrame.origin, on: winEl)
            // Step 3: apply final target size
            if allowResize {
                setSize(targetFrame.size, on: winEl)
            }
            // Step 4: re-assert origin in case resize shifted it
            setPosition(targetFrame.origin, on: winEl)
        } else {
            // Same-display: Position -> Size -> Position
            setPosition(targetFrame.origin, on: winEl)
            if allowResize {
                setSize(targetFrame.size, on: winEl)
            }
            setPosition(targetFrame.origin, on: winEl)
        }

        // Minimum window size overflow calibration
        guard let actualSize = readSize(of: winEl),
              let actualOrigin = readPosition(of: winEl) else {
            return targetFrame
        }

        if let visible = clampToVisibleQuartz {
            let clamped = LayoutGeometry.clampQuartzOrigin(
                origin: actualOrigin,
                actualSize: actualSize,
                visibleQuartzFrame: visible
            )
            if abs(clamped.x - actualOrigin.x) > 1 || abs(clamped.y - actualOrigin.y) > 1 {
                setPosition(clamped, on: winEl)
                return CGRect(origin: clamped, size: actualSize)
            }
        }

        return CGRect(origin: actualOrigin, size: actualSize)
    }

    // MARK: - Low-level AX Helpers

    private func readPosition(of element: AXUIElement) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &value) == .success,
              let axVal = value,
              CFGetTypeID(axVal) == AXValueGetTypeID() else {
            return nil
        }
        var pt = CGPoint.zero
        return AXValueGetValue(axVal as! AXValue, .cgPoint, &pt) ? pt : nil
    }

    private func readSize(of element: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &value) == .success,
              let axVal = value,
              CFGetTypeID(axVal) == AXValueGetTypeID() else {
            return nil
        }
        var sz = CGSize.zero
        return AXValueGetValue(axVal as! AXValue, .cgSize, &sz) ? sz : nil
    }

    private func setPosition(_ point: CGPoint, on element: AXUIElement) {
        var pt = point
        if let val = AXValueCreate(.cgPoint, &pt) {
            AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, val)
        }
    }

    private func setSize(_ size: CGSize, on element: AXUIElement) {
        var sz = size
        if let val = AXValueCreate(.cgSize, &sz) {
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, val)
        }
    }

    private func readStringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private func readBoolAttribute(_ element: AXUIElement, _ attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let num = value as? NSNumber else {
            return nil
        }
        return num.boolValue
    }

    /// Public-API lookup of `CGWindowNumber` matching PID and approximate Quartz frame.
    private func lookupCGWindowNumber(pid: pid_t, quartzFrame: CGRect) -> Int32 {
        guard let infoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return 0
        }

        var bestID: Int32 = 0
        var bestScore = CGFloat.greatestFiniteMagnitude

        for info in infoList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == pid,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let winID = info[kCGWindowNumber as String] as? Int32,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                continue
            }
            let diff = abs(bounds.origin.x - quartzFrame.origin.x)
                + abs(bounds.origin.y - quartzFrame.origin.y)
                + abs(bounds.width - quartzFrame.width)
                + abs(bounds.height - quartzFrame.height)
            if diff < bestScore {
                bestScore = diff
                bestID = winID
            }
        }
        return bestScore < 40 ? bestID : 0
    }
}
