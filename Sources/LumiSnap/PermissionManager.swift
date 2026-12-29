import Foundation
import AppKit
import ApplicationServices
import LumiSnapCore

public enum PermissionManager {
    public static let statusDidChangeNotification = Notification.Name("LumiSnapPermissionStatusDidChange")

    /// Checks whether Accessibility permission is currently granted without triggering a prompt.
    public static var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    /// Prompts macOS to show the Accessibility permission sheet if not yet granted.
    @discardableResult
    public static func requestAccessibilityPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Shows a floating, always-visible modal alert guiding the user to enable Accessibility permission.
    @MainActor
    @discardableResult
    public static func ensureAccessibilityPermissionWithAlert() -> Bool {
        if hasAccessibilityPermission { return true }
        _ = requestAccessibilityPermission()
        if hasAccessibilityPermission { return true }

        let alert = NSAlert()
        alert.messageText = L10n.tr("需要「辅助功能」权限", "Accessibility Access Required")
        alert.informativeText = L10n.tr(
            "LumiSnap 需要辅助功能权限才能移动、调整其他应用的窗口以及响应拖拽贴边吸附。\n\n请在「系统设置 → 隐私与安全性 → 辅助功能」中打开 LumiSnap 开关，授权后将自动生效。",
            "LumiSnap needs Accessibility permission to move and resize windows and detect drag-to-edge snapping.\n\nEnable LumiSnap in System Settings → Privacy & Security → Accessibility. It will activate automatically once granted."
        )
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.tr("打开系统设置", "Open System Settings"))
        alert.addButton(withTitle: L10n.tr("稍后", "Later"))
        alert.window.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            openAccessibilitySettings()
        }
        return false
    }
}
