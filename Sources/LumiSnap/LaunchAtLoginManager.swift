import Foundation
import AppKit
import ServiceManagement
import LumiSnapCore

/// Reliable Launch at Login manager:
/// Uses SMAppService when permitted, and transparently falls back to a standard user LaunchAgent
/// (`~/Library/LaunchAgents/com.pikecode.LumiSnap.plist`) for ad-hoc signed open-source builds.
public enum LaunchAtLoginManager {
    public static let statusDidChangeNotification = Notification.Name("LumiSnapLaunchAtLoginDidChange")

    private static let launchAgentLabel = "com.pikecode.LumiSnap"

    private static var launchAgentURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent("Library/LaunchAgents/\(launchAgentLabel).plist")
    }

    private static var hasLaunchAgentPlist: Bool {
        FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    public static var isEnabled: Bool {
        let status = SMAppService.mainApp.status
        if status == .enabled || status == .requiresApproval {
            return true
        }
        return hasLaunchAgentPlist
    }

    public static var statusDescription: String {
        if SMAppService.mainApp.status == .enabled || hasLaunchAgentPlist {
            return L10n.tr("已开启", "Enabled")
        }
        if SMAppService.mainApp.status == .requiresApproval {
            return L10n.tr("需在系统设置“登录项”中允许", "Needs approval in System Login Items")
        }
        return L10n.tr("未开启", "Disabled")
    }

    @discardableResult
    public static func setEnabled(_ enabled: Bool) -> Error? {
        defer {
            NotificationCenter.default.post(name: statusDidChangeNotification, object: nil)
        }

        if enabled {
            do {
                try SMAppService.mainApp.register()
                let status = SMAppService.mainApp.status
                if status == .enabled || status == .requiresApproval {
                    try? FileManager.default.removeItem(at: launchAgentURL)
                    return nil
                }
            } catch {
                // Ad-hoc unsigned builds may fail SMAppService registration -> fallback to LaunchAgent
            }
            return installLaunchAgentPlist()
        } else {
            try? SMAppService.mainApp.unregister()
            if hasLaunchAgentPlist {
                do {
                    try FileManager.default.removeItem(at: launchAgentURL)
                } catch {
                    return error
                }
            }
            return nil
        }
    }

    public static func openLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func installLaunchAgentPlist() -> Error? {
        let appPath: String
        if Bundle.main.bundlePath.hasSuffix(".app") {
            appPath = Bundle.main.bundlePath
        } else {
            appPath = "/Applications/LumiSnap.app"
        }

        let plist: [String: Any] = [
            "Label": launchAgentLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", appPath],
            "RunAtLoad": true,
            "KeepAlive": false
        ]

        do {
            let dir = launchAgentURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: launchAgentURL, options: .atomic)
            return nil
        } catch {
            return error
        }
    }
}
