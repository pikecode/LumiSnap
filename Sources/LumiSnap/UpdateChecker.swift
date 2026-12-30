import Foundation
import AppKit
import LumiSnapCore

/// Checks GitHub Releases (pikecode/LumiSnap) for newer versions and lets users jump straight to download.
@MainActor
public final class UpdateChecker {
    public static let shared = UpdateChecker()

    public static let currentVersion: String = {
        if Bundle.main.bundleIdentifier == "com.pikecode.LumiSnap",
           let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            return ver
        }
        // SwiftPM runs and tests have no application Info.plist.
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("VERSION")
        return (try? String(contentsOf: file, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "0.0.0"
    }()

    private let releasesAPIURL = URL(string: "https://api.github.com/repos/pikecode/LumiSnap/releases/latest")!
    private let releasesWebURL = URL(string: "https://github.com/pikecode/LumiSnap/releases")!

    private init() {}

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
        let tag_name: String
        let name: String?
        let html_url: String
        let body: String?
        let assets: [Asset]?
    }

    public func checkForUpdates(silentIfLatest: Bool = false) {
        if !silentIfLatest {
            FloatingHUDToast.show(L10n.tr("正在检查更新…", "Checking for updates…"), icon: "arrow.triangle.2.circlepath", duration: 1.4)
        }

        var request = URLRequest(url: releasesAPIURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("LumiSnap/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10

        Task {
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard statusCode == 200 else {
                    await MainActor.run {
                        if !silentIfLatest {
                            self.showCheckFailedAlert(reason: statusCode == 404
                                ? L10n.tr("尚未发布正式 Release（HTTP 404）", "No release available yet (HTTP 404)")
                                : L10n.tr("GitHub 接口返回状态码 \(statusCode)", "GitHub returned HTTP \(statusCode)"))
                        }
                    }
                    return
                }

                let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
                let remoteVer = release.tag_name
                let hasUpdate = SemanticVersionComparator.isNewer(remote: remoteVer, than: Self.currentVersion)

                await MainActor.run {
                    if hasUpdate {
                        self.showUpdateAvailableAlert(release: release)
                    } else if !silentIfLatest {
                        let alert = NSAlert()
                        alert.messageText = L10n.tr("当前已是最新版本", "You're Up to Date")
                        alert.informativeText = L10n.tr(
                            "LumiSnap v\(Self.currentVersion) 已是最新版本（GitHub 最新版：\(remoteVer)）。",
                            "LumiSnap v\(Self.currentVersion) is the latest version (GitHub latest: \(remoteVer))."
                        )
                        alert.alertStyle = .informational
                        alert.addButton(withTitle: L10n.tr("好", "OK"))
                        alert.window.level = .floating
                        NSApp.activate(ignoringOtherApps: true)
                        alert.runModal()
                    }
                }
            } catch {
                await MainActor.run {
                    if !silentIfLatest {
                        self.showCheckFailedAlert(reason: error.localizedDescription)
                    }
                }
            }
        }
    }

    private func showUpdateAvailableAlert(release: GitHubRelease) {
        let alert = NSAlert()
        alert.messageText = L10n.tr("发现新版本 \(release.tag_name)", "Update Available: \(release.tag_name)")
        let summary = (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let clipped = summary.count > 360 ? String(summary.prefix(360)) + "…" : summary
        alert.informativeText = L10n.tr(
            "当前版本：v\(Self.currentVersion)\n最新版本：\(release.tag_name)\n\n" + (clipped.isEmpty ? "包含新功能与优化改进。" : clipped),
            "Current: v\(Self.currentVersion)\nLatest: \(release.tag_name)\n\n" + (clipped.isEmpty ? "Includes new features and improvements." : clipped)
        )
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.tr("前往下载", "Download"))
        alert.addButton(withTitle: L10n.tr("稍后提醒", "Later"))
        alert.window.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            if let dmgAsset = release.assets?.first(where: { $0.name.hasSuffix(".dmg") }),
               let url = URL(string: dmgAsset.browser_download_url),
               SemanticVersionComparator.isTrustedReleaseURL(url) {
                NSWorkspace.shared.open(url)
            } else if let url = URL(string: release.html_url),
                      SemanticVersionComparator.isTrustedReleaseURL(url) {
                NSWorkspace.shared.open(url)
            } else {
                NSWorkspace.shared.open(releasesWebURL)
            }
        }
    }

    private func showCheckFailedAlert(reason: String) {
        let alert = NSAlert()
        alert.messageText = L10n.tr("检查更新失败", "Update Check Failed")
        alert.informativeText = L10n.tr(
            "无法连接 GitHub Releases：\(reason)\n\n你也可以直接访问 Releases 页面手动查看。",
            "Could not reach GitHub Releases: \(reason)\n\nYou can also open the Releases page manually."
        )
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.tr("打开 Releases 页面", "Open Releases Page"))
        alert.addButton(withTitle: L10n.tr("关闭", "Close"))
        alert.window.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(releasesWebURL)
        }
    }
}
