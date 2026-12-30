import AppKit
import LumiSnapCore

/// WindowManager may omit defaults or change preference names. Unknown values never imply a conflict.
struct SystemTiling {
    enum Gesture: String, CaseIterable {
        case sides = "EnableTilingByEdgeDrag"
        case top = "EnableTopTilingByEdgeDrag"
        case option = "EnableTilingOptionAccelerator"

        var label: String {
            switch self {
            case .sides: return L10n.tr("拖到左右边缘平铺", "Drag to a side edge to tile")
            case .top: return L10n.tr("拖到菜单栏填充屏幕", "Drag to the menu bar to fill")
            case .option: return L10n.tr("按住 ⌥ 拖动平铺", "Hold ⌥ while dragging to tile")
            }
        }
    }

    let enabled: [Gesture]
    let unknown: [Gesture]

    init(usesOptionGrid: Bool, preferences: [String: Any]) {
        let relevant = Gesture.allCases.filter { $0 != .option || usesOptionGrid }
        enabled = relevant.filter { (preferences[$0.rawValue] as? NSNumber)?.boolValue == true }
        unknown = relevant.filter { !(preferences[$0.rawValue] is NSNumber) }
    }

    @MainActor
    static func current() -> Self? {
        guard #available(macOS 15, *), AppSettingsStore.shared.dragSnapEnabled else { return nil }
        let domain = UserDefaults.standard.persistentDomain(forName: "com.apple.WindowManager") ?? [:]
        let check = Self(usesOptionGrid: AppSettingsStore.shared.customGridModifier == .option, preferences: domain)
        return check.enabled.isEmpty && check.unknown.isEmpty ? nil : check
    }

    @MainActor
    func showGuidance() {
        let alert = NSAlert()
        alert.messageText = L10n.tr("检查 macOS 窗口平铺", "Check macOS Window Tiling")
        var lines = [L10n.tr(
            "如果拖动窗口时出现两个预览框或窗口跳动，可在「系统设置 → 桌面与程序坞 → 窗口」关闭重叠的手势。",
            "If you see two previews or windows jump, turn off overlapping gestures in System Settings → Desktop & Dock → Windows."
        )]
        if !enabled.isEmpty {
            lines.append(L10n.tr("系统已开启", "Enabled in macOS") + "\n" + enabled.map(\.label).joined(separator: "\n"))
        }
        if !unknown.isEmpty {
            lines.append(L10n.tr("请在系统设置中核对", "Check in System Settings") + "\n" + unknown.map(\.label).joined(separator: "\n"))
        }
        lines.append(L10n.tr(
            "也可暂停 LumiSnap 拖拽吸附和拖拽网格，保留快捷键。可从菜单栏重新开启。",
            "You can also pause LumiSnap drag snapping and the drag grid. Shortcuts stay available. Resume from the menu bar."
        ))
        alert.informativeText = lines.joined(separator: "\n\n")
        alert.addButton(withTitle: L10n.tr("打开桌面与程序坞", "Open Desktop & Dock"))
        alert.addButton(withTitle: L10n.tr("取消", "Cancel"))
        alert.addButton(withTitle: L10n.tr("暂停 LumiSnap 拖拽吸附", "Pause LumiSnap Drag Snapping"))
        NSApp.activate(ignoringOtherApps: true)
        alert.window.level = .floating
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        case .alertThirdButtonReturn:
            AppSettingsStore.shared.dragSnapEnabled = false
        default:
            break
        }
    }
}
