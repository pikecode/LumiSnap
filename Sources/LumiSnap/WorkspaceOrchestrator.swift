import Foundation
import AppKit
import LumiSnapCore

/// Captures live desktop window arrangements into editable `WorkspacePreset`s and
/// orchestrates one-click restoration (including auto-launching closed apps when enabled).
@MainActor
public final class WorkspaceOrchestrator {
    public static let shared = WorkspaceOrchestrator()

    private init() {}

    /// Snapshots all visible standard windows across connected displays into a new `WorkspacePreset`.
    public func captureCurrentDesktop(named name: String) -> WorkspacePreset? {
        guard PermissionManager.hasAccessibilityPermission else {
            PermissionManager.ensureAccessibilityPermissionWithAlert()
            return nil
        }

        let displays = AccessibilityWindowManager.shared.currentDisplays()
        guard !displays.isEmpty else { return nil }

        let windows = AccessibilityWindowManager.shared.allVisibleEligibleWindows()
        var rules: [WorkspaceWindowRule] = []

        for win in windows {
            guard let bid = win.bundleIdentifier,
                  let placement = WorkspaceMatcher.capturePlacement(windowQuartzFrame: win.quartzFrame, in: displays) else {
                continue
            }
            rules.append(WorkspaceWindowRule(
                bundleIdentifier: bid,
                appName: win.appName,
                displayTarget: placement.displayTarget,
                normalizedRect: placement.normalizedRect,
                launchIfNotRunning: true
            ))
        }

        guard !rules.isEmpty else { return nil }

        // Keep predictable order: primary display first, then left-to-right, then app name
        rules.sort { lhs, rhs in
            if lhs.appName != rhs.appName {
                return lhs.appName.localizedCaseInsensitiveCompare(rhs.appName) == .orderedAscending
            }
            return lhs.normalizedRect.x < rhs.normalizedRect.x
        }

        return WorkspacePreset(
            name: name,
            symbolName: "macwindow.on.rectangle",
            rules: rules,
            shortcut: nil
        )
    }

    /// Applies a `WorkspacePreset`, launching missing apps if configured and arranging every matched window.
    public func applyWorkspace(_ preset: WorkspacePreset) {
        guard PermissionManager.hasAccessibilityPermission else {
            PermissionManager.ensureAccessibilityPermissionWithAlert()
            return
        }

        guard !preset.rules.isEmpty else {
            if AppSettingsStore.shared.showHUDFeedback {
                FloatingHUDToast.show(
                    L10n.tr("工作区「\(preset.name)」暂无窗口规则", "Workspace \"\(preset.name)\" has no window rules"),
                    icon: "info.circle",
                    duration: 1.6
                )
            }
            return
        }

        Task { @MainActor in
            let displays = AccessibilityWindowManager.shared.currentDisplays()
            guard !displays.isEmpty else { return }

            var arrangedCount = 0
            var launchedBundleIDs: Set<String> = []

            // 1. Launch any required non-running apps concurrently first
            let rulesNeedingLaunch = preset.rules.filter { rule in
                guard rule.launchIfNotRunning else { return false }
                let running = NSRunningApplication.runningApplications(withBundleIdentifier: rule.bundleIdentifier)
                    .filter { !$0.isTerminated }
                return running.isEmpty
            }

            for rule in rulesNeedingLaunch where !launchedBundleIDs.contains(rule.bundleIdentifier) {
                launchedBundleIDs.insert(rule.bundleIdentifier)
                if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: rule.bundleIdentifier) {
                    let config = NSWorkspace.OpenConfiguration()
                    config.activates = false
                    _ = try? await NSWorkspace.shared.openApplication(at: appURL, configuration: config)
                }
            }

            // If we launched apps, wait briefly for their initial windows to materialize (up to 2.8s)
            if !launchedBundleIDs.isEmpty {
                let deadline = Date().addingTimeInterval(2.8)
                while Date() < deadline {
                    let allReady = launchedBundleIDs.allSatisfy { bid in
                        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bid).first else {
                            return false
                        }
                        return !AccessibilityWindowManager.shared.visibleEligibleWindows(for: app).isEmpty
                    }
                    if allReady { break }
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
            }

            // 2. Place each rule on an available window of its app
            var usedKeys: Set<WindowKey> = []

            for rule in preset.rules {
                guard let targetDisplay = WorkspaceMatcher.resolveDisplay(for: rule.displayTarget, in: displays) else {
                    continue
                }
                let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: rule.bundleIdentifier)
                    .filter { !$0.isTerminated }
                guard let app = runningApps.first else { continue }

                if app.isHidden {
                    app.unhide()
                }

                let candidateWindows = AccessibilityWindowManager.shared.visibleEligibleWindows(for: app)
                guard let window = candidateWindows.first(where: { !usedKeys.contains($0.windowKey) })
                    ?? candidateWindows.first else {
                    continue
                }

                usedKeys.insert(window.windowKey)
                let result = AccessibilityWindowManager.shared.performCustomSnap(
                    normalizedRect: rule.normalizedRect,
                    label: preset.name,
                    on: window,
                    targetDisplayID: targetDisplay.id,
                    promptPermissionIfNeeded: false
                )
                if case .snappedCustom = result {
                    arrangedCount += 1
                }
            }

            if AppSettingsStore.shared.showHUDFeedback {
                if arrangedCount > 0 {
                    FloatingHUDToast.show(
                        L10n.tr("已应用「\(preset.name)」· 排版 \(arrangedCount) 个窗口", "Applied \"\(preset.name)\" · \(arrangedCount) window(s)"),
                        icon: preset.symbolName,
                        duration: 1.8
                    )
                } else {
                    FloatingHUDToast.show(
                        L10n.tr("未找到可排版的匹配窗口", "No matching windows found for workspace"),
                        icon: "info.circle",
                        tint: .systemOrange,
                        duration: 1.8
                    )
                }
            }
        }
    }
}
