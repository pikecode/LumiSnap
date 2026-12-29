import Foundation
import AppKit
import UniformTypeIdentifiers
import LumiSnapCore

/// Native macOS Sonoma/Sequoia-style Settings window with translucent sidebar navigation,
/// Apple grouped inset cards, native controls, aligned keycap shortcut recorders, live gap preview,
/// and automatic Light/Dark appearance adaptation.
@MainActor
public final class SettingsWindowController: NSWindowController {
    public static let shared = SettingsWindowController()

    public enum Pane: Int, CaseIterable {
        case general = 0
        case shortcuts = 1
        case snapAndGaps = 2
        case exclusionsAndPrivacy = 3

        public var title: String {
            switch self {
            case .general:              return L10n.tr("通用", "General")
            case .shortcuts:            return L10n.tr("快捷键", "Shortcuts")
            case .snapAndGaps:          return L10n.tr("吸附与间距", "Snap & Gaps")
            case .exclusionsAndPrivacy: return L10n.tr("排除与权限", "Privacy & Apps")
            }
        }

        public var headerTitle: String {
            switch self {
            case .general:              return L10n.tr("通用与启动", "General & Startup")
            case .shortcuts:            return L10n.tr("全局快捷键", "Global Shortcuts")
            case .snapAndGaps:          return L10n.tr("拖拽吸附与窗口间距", "Drag Snap & Window Gaps")
            case .exclusionsAndPrivacy: return L10n.tr("排除应用与系统权限", "Excluded Apps & Privacy")
            }
        }

        public var symbolName: String {
            switch self {
            case .general:              return "gearshape.fill"
            case .shortcuts:            return "command"
            case .snapAndGaps:          return "rectangle.split.2x1.fill"
            case .exclusionsAndPrivacy: return "hand.raised.fill"
            }
        }

        public var badgeColor: NSColor {
            switch self {
            case .general:              return NSColor(srgbRed: 0.50, green: 0.52, blue: 0.57, alpha: 1)
            case .shortcuts:            return .systemIndigo
            case .snapAndGaps:          return .systemTeal
            case .exclusionsAndPrivacy: return .systemBlue
            }
        }
    }

    private let settings = AppSettingsStore.shared
    public private(set) var selectedPane: Pane = .general

    // Shell views
    private var sidebarRows: [Pane: SidebarTabRowView] = [:]
    private var paneTitleLabel: NSTextField?
    private var headerActionHost: NSStackView?
    private var detailScrollView: NSScrollView?
    private var detailDocumentHost: NSView?

    // General controls
    private var launchAtLoginSwitch: NSSwitch?
    private var launchSubtitleLabel: NSTextField?
    private var languagePopup: NSPopUpButton?
    private var cycleSwitch: NSSwitch?
    private var hudSwitch: NSSwitch?

    // Shortcuts controls
    private var recordingAction: SnapAction?
    private var keyMonitor: Any?
    private var shortcutButtons: [SnapAction: KeycapRecorderButton] = [:]
    private var shortcutClearButtons: [SnapAction: NSButton] = [:]
    private var conflictBadges: [SnapAction: NSView] = [:]

    // Snap & Gaps controls
    private var dragSnapSwitch: NSSwitch?
    private var previewSwitch: NSSwitch?
    private var bottomEdgeSegmented: NSSegmentedControl?
    private var outerPaddingSlider: NSSlider?
    private var outerPaddingValueLabel: NSTextField?
    private var innerGapSlider: NSSlider?
    private var innerGapValueLabel: NSTextField?
    private var ignoreMaxPaddingSwitch: NSSwitch?
    private var gapDiagramView: GapPreviewDiagramView?

    // Exclusions & Privacy controls
    private var axPermPill: PermissionStatusPill?
    private var axPermButton: NSButton?
    private var excludedListHost: NSStackView?

    private init() {
        let win = SettingsPanelWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 616),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.minSize = NSSize(width: 720, height: 520)
        win.maxSize = NSSize(width: 960, height: 820)
        win.isReleasedWhenClosed = false
        win.backgroundColor = .windowBackgroundColor
        super.init(window: win)

        win.onSelectPaneIndex = { [weak self] idx in
            if let pane = Pane(rawValue: idx) {
                self?.selectPane(pane)
            }
        }
        win.onEscapePressed = { [weak self] in
            guard let self else { return false }
            if self.recordingAction != nil {
                self.cancelShortcutRecording()
                return true
            }
            return false
        }

        buildShellUI()
        selectPane(.general)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowWillClose),
            name: NSWindow.willCloseNotification,
            object: win
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleHotkeyStatusChanged),
            name: GlobalHotkeyManager.statusDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLaunchAtLoginChanged),
            name: LaunchAtLoginManager.statusDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePermissionStatusChanged),
            name: PermissionManager.statusDidChangeNotification,
            object: nil
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func show(pane: Pane? = nil) {
        if let pane {
            selectPane(pane)
        } else {
            refreshAllUI()
        }
        guard let win = window else { return }

        if !win.isVisible {
            positionOnActiveScreen(win)
            win.contentView?.layoutSubtreeIfNeeded()
        }

        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        win.makeKeyAndOrderFront(nil)
    }

    public func selectPane(_ pane: Pane) {
        cancelShortcutRecording()
        selectedPane = pane

        for (p, row) in sidebarRows {
            row.isSelected = (p == pane)
        }
        paneTitleLabel?.stringValue = pane.headerTitle
        window?.title = "LumiSnap — \(pane.title)"

        rebuildHeaderActions(for: pane)
        renderDetailPane(pane)
        refreshAllUI()
    }

    private func positionOnActiveScreen(_ win: NSWindow) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w = win.frame.width
        let h = win.frame.height
        let x = vf.midX - w / 2
        let y = min(max(vf.minY + 24, vf.midY - h / 2 + 20), vf.maxY - h - 20)
        win.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
    }

    @objc private func windowWillClose() {
        cancelShortcutRecording()
    }

    @objc private func handleHotkeyStatusChanged() {
        refreshSidebarAlertDots()
        refreshShortcutsUI()
    }

    @objc private func handleLaunchAtLoginChanged() {
        refreshGeneralUI()
    }

    @objc private func handlePermissionStatusChanged() {
        refreshSidebarAlertDots()
        refreshPrivacyUI()
    }

    // MARK: - Window Shell

    private func buildShellUI() {
        guard let contentView = window?.contentView else { return }
        for sub in contentView.subviews { sub.removeFromSuperview() }
        sidebarRows.removeAll()

        let sidebar = NSVisualEffectView()
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        sidebar.state = .followsWindowActiveState
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(sidebar)

        let divider = DynamicSurfaceView(background: { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor.labelColor.withAlphaComponent(isDark ? 0.14 : 0.10)
        })
        divider.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(divider)

        let detailBg = DynamicSurfaceView(background: { _ in .windowBackgroundColor })
        detailBg.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(detailBg)

        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: contentView.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 196),

            divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            divider.topAnchor.constraint(equalTo: contentView.topAnchor),
            divider.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),

            detailBg.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            detailBg.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            detailBg.topAnchor.constraint(equalTo: contentView.topAnchor),
            detailBg.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])

        // Sidebar stack
        let sideStack = NSStackView()
        sideStack.orientation = .vertical
        sideStack.alignment = .leading
        sideStack.spacing = 3
        sideStack.edgeInsets = NSEdgeInsets(top: 40, left: 10, bottom: 14, right: 10)
        sideStack.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(sideStack)
        NSLayoutConstraint.activate([
            sideStack.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            sideStack.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            sideStack.topAnchor.constraint(equalTo: sidebar.topAnchor),
            sideStack.bottomAnchor.constraint(lessThanOrEqualTo: sidebar.bottomAnchor)
        ])

        // Brand row
        let brandRow = NSStackView()
        brandRow.orientation = .horizontal
        brandRow.alignment = .centerY
        brandRow.spacing = 9
        brandRow.edgeInsets = NSEdgeInsets(top: 6, left: 6, bottom: 14, right: 6)

        let appIconView = NSImageView()
        appIconView.image = NSApp.applicationIconImage
        appIconView.imageScaling = .scaleProportionallyUpOrDown
        appIconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            appIconView.widthAnchor.constraint(equalToConstant: 28),
            appIconView.heightAnchor.constraint(equalToConstant: 28)
        ])
        brandRow.addArrangedSubview(appIconView)

        let brandText = NSStackView()
        brandText.orientation = .vertical
        brandText.alignment = .leading
        brandText.spacing = 0

        let appName = NSTextField(labelWithString: "LumiSnap")
        appName.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        appName.textColor = .labelColor
        brandText.addArrangedSubview(appName)

        let appVer = NSTextField(labelWithString: "v\(UpdateChecker.currentVersion)")
        appVer.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        appVer.textColor = .secondaryLabelColor
        brandText.addArrangedSubview(appVer)

        brandRow.addArrangedSubview(brandText)
        sideStack.addArrangedSubview(brandRow)

        for pane in Pane.allCases {
            let row = SidebarTabRowView(
                title: pane.title,
                symbolName: pane.symbolName,
                badgeColor: pane.badgeColor
            )
            row.onClick = { [weak self] in
                self?.selectPane(pane)
            }
            sidebarRows[pane] = row
            sideStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: sideStack.widthAnchor, constant: -20).isActive = true
        }

        // Detail header bar
        let headerBar = NSView()
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        detailBg.addSubview(headerBar)

        let titleLbl = NSTextField(labelWithString: "")
        titleLbl.font = NSFont.systemFont(ofSize: 17, weight: .semibold)
        titleLbl.textColor = .labelColor
        titleLbl.translatesAutoresizingMaskIntoConstraints = false
        paneTitleLabel = titleLbl
        headerBar.addSubview(titleLbl)

        let actionHost = NSStackView()
        actionHost.orientation = .horizontal
        actionHost.alignment = .centerY
        actionHost.spacing = 8
        actionHost.translatesAutoresizingMaskIntoConstraints = false
        headerActionHost = actionHost
        headerBar.addSubview(actionHost)

        let headerSep = DynamicSurfaceView(background: { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor.labelColor.withAlphaComponent(isDark ? 0.12 : 0.08)
        })
        headerSep.translatesAutoresizingMaskIntoConstraints = false
        detailBg.addSubview(headerSep)

        // Scrollable detail area
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        detailBg.addSubview(scroll)
        detailScrollView = scroll

        let docHost = SettingsFlippedView()
        docHost.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = docHost
        detailDocumentHost = docHost

        NSLayoutConstraint.activate([
            headerBar.leadingAnchor.constraint(equalTo: detailBg.leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: detailBg.trailingAnchor),
            headerBar.topAnchor.constraint(equalTo: detailBg.topAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: 52),

            titleLbl.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 22),
            titleLbl.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor, constant: 1),

            actionHost.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -22),
            actionHost.centerYAnchor.constraint(equalTo: titleLbl.centerYAnchor),

            headerSep.leadingAnchor.constraint(equalTo: detailBg.leadingAnchor),
            headerSep.trailingAnchor.constraint(equalTo: detailBg.trailingAnchor),
            headerSep.topAnchor.constraint(equalTo: headerBar.bottomAnchor),
            headerSep.heightAnchor.constraint(equalToConstant: 1),

            scroll.leadingAnchor.constraint(equalTo: detailBg.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: detailBg.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: headerSep.bottomAnchor),
            scroll.bottomAnchor.constraint(equalTo: detailBg.bottomAnchor),

            docHost.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])

        refreshSidebarAlertDots()
    }

    private func rebuildHeaderActions(for pane: Pane) {
        guard let host = headerActionHost else { return }
        for v in host.arrangedSubviews {
            host.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        switch pane {
        case .shortcuts:
            let resetBtn = makeCompactButton(title: L10n.tr("恢复默认", "Reset Defaults")) { [weak self] in
                self?.resetShortcuts()
            }
            host.addArrangedSubview(resetBtn)
        case .exclusionsAndPrivacy:
            let refreshBtn = makeCompactButton(title: L10n.tr("刷新状态", "Refresh")) { [weak self] in
                self?.refreshPrivacyUI()
                self?.refreshSidebarAlertDots()
            }
            host.addArrangedSubview(refreshBtn)
        default:
            break
        }
    }

    private func renderDetailPane(_ pane: Pane) {
        guard let docHost = detailDocumentHost else { return }
        for sub in docHost.subviews { sub.removeFromSuperview() }

        let content: NSView
        switch pane {
        case .general:              content = buildGeneralPane()
        case .shortcuts:            content = buildShortcutsPane()
        case .snapAndGaps:          content = buildSnapAndGapsPane()
        case .exclusionsAndPrivacy: content = buildExclusionsAndPrivacyPane()
        }

        content.translatesAutoresizingMaskIntoConstraints = false
        docHost.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: docHost.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: docHost.trailingAnchor),
            content.topAnchor.constraint(equalTo: docHost.topAnchor),
            content.bottomAnchor.constraint(equalTo: docHost.bottomAnchor)
        ])
        detailScrollView?.contentView.scroll(to: .zero)
        detailScrollView?.reflectScrolledClipView(detailScrollView!.contentView)
    }

    // MARK: - Pane 1: General

    private func buildGeneralPane() -> NSView {
        let stack = makePaneStack()

        // Startup & Language
        let launchSw = makeSwitch(action: #selector(toggleLaunchAtLogin(_:)))
        launchAtLoginSwitch = launchSw
        let (launchRow, launchSub) = makeSettingRowWithSubtitleRef(
            title: L10n.tr("开机自动启动", "Launch at Login"),
            subtitle: LaunchAtLoginManager.statusDescription,
            trailing: launchSw
        )
        launchSubtitleLabel = launchSub

        let langPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        langPopup.controlSize = .regular
        for lang in AppLanguage.allCases {
            langPopup.addItem(withTitle: lang.displayName)
        }
        langPopup.target = self
        langPopup.action = #selector(languageChanged(_:))
        languagePopup = langPopup
        let langRow = makeSettingRow(
            title: L10n.tr("界面语言", "Language"),
            subtitle: L10n.tr("切换后即时生效", "Applies immediately"),
            trailing: langPopup
        )

        addFullWidth(makeSectionGroup(
            title: L10n.tr("系统与语言", "System & Language"),
            rows: [launchRow, langRow]
        ), to: stack)

        // Snapping behavior
        let cycleSw = makeSwitch(action: #selector(toggleCycleShortcut(_:)))
        cycleSwitch = cycleSw
        let cycleRow = makeSettingRow(
            title: L10n.tr("连按快捷键循环切换比例", "Cycle Sizes on Repeated Shortcut"),
            subtitle: L10n.tr("连续按下左/右/上/下半屏时在 1/2 → 2/3 → 1/3 之间循环", "Pressing half-screen shortcuts repeatedly cycles 1/2 → 2/3 → 1/3"),
            trailing: cycleSw
        )

        let hudSw = makeSwitch(action: #selector(toggleHUDFeedback(_:)))
        hudSwitch = hudSw
        let hudRow = makeSettingRow(
            title: L10n.tr("显示轻提示胶囊", "Show Floating HUD Feedback"),
            subtitle: L10n.tr("触发分屏、还原或跨屏时在顶部显示短暂状态提示", "Shows a brief translucent status pill when snapping or restoring"),
            trailing: hudSw
        )

        addFullWidth(makeSectionGroup(
            title: L10n.tr("分屏体验", "Snapping Experience"),
            rows: [cycleRow, hudRow]
        ), to: stack)

        // Updates
        let checkBtn = makeCompactButton(title: L10n.tr("检查更新", "Check for Updates")) {
            UpdateChecker.shared.checkForUpdates(silentIfLatest: false)
        }
        let updateRow = makeSettingRow(
            title: L10n.tr("LumiSnap v\(UpdateChecker.currentVersion)", "LumiSnap v\(UpdateChecker.currentVersion)"),
            subtitle: L10n.tr("免费开源 · 100% 本地离线 · 原生 AppKit 零依赖", "Open Source · 100% Local Offline · Zero-Dependency AppKit"),
            trailing: checkBtn
        )
        addFullWidth(makeSectionGroup(
            title: L10n.tr("版本与更新", "Version & Updates"),
            rows: [updateRow]
        ), to: stack)

        return stack
    }

    // MARK: - Pane 2: Shortcuts

    private func buildShortcutsPane() -> NSView {
        shortcutButtons.removeAll()
        shortcutClearButtons.removeAll()
        conflictBadges.removeAll()

        let stack = makePaneStack()

        let tipLabel = NSTextField(wrappingLabelWithString: L10n.tr(
            "点击右侧按键胶囊后按下组合键即可录制，按 ESC 取消。所有快捷键均通过系统级全局热键低延迟响应。",
            "Click any keycap pill and press a shortcut with modifiers to record. Press ESC to cancel."
        ))
        tipLabel.font = NSFont.systemFont(ofSize: 11.5)
        tipLabel.textColor = .secondaryLabelColor
        addFullWidth(tipLabel, to: stack)

        for category in SnapActionCategory.allCases {
            var rows: [NSView] = []
            for action in SnapAction.actions(in: category) {
                let badge = makeConflictBadge()
                badge.isHidden = true
                conflictBadges[action] = badge

                let keycap = KeycapRecorderButton()
                keycap.onClick = { [weak self] in
                    self?.beginRecording(for: action)
                }
                shortcutButtons[action] = keycap

                let clearBtn = makeIconClearButton(tooltip: L10n.tr("清除快捷键", "Clear Shortcut")) { [weak self] in
                    self?.clearShortcut(for: action)
                }
                shortcutClearButtons[action] = clearBtn

                let trailing = makeHorizontalPair([badge, keycap, clearBtn], spacing: 8)
                let row = makeIconSettingRow(symbol: action.symbolName, title: action.title, trailing: trailing)
                rows.append(row)
            }
            addFullWidth(makeSectionGroup(title: category.title, rows: rows), to: stack)
        }

        return stack
    }

    // MARK: - Pane 3: Snap & Gaps

    private func buildSnapAndGapsPane() -> NSView {
        let stack = makePaneStack()

        // Drag-to-snap
        let dragSw = makeSwitch(action: #selector(toggleDragSnap(_:)))
        dragSnapSwitch = dragSw
        let dragRow = makeSettingRow(
            title: L10n.tr("启用拖拽贴边吸附", "Enable Drag-to-Edge Snap"),
            subtitle: L10n.tr("拖动窗口靠近屏幕四边或四角时自动吸附分屏，按 ESC 可取消", "Drag any window to screen edges or corners to snap; press ESC to cancel"),
            trailing: dragSw
        )

        let prevSw = makeSwitch(action: #selector(toggleSnapPreview(_:)))
        previewSwitch = prevSw
        let prevRow = makeSettingRow(
            title: L10n.tr("显示毛玻璃落点预览", "Show Frosted Glass Drop Preview"),
            subtitle: L10n.tr("拖拽触发热区时实时展示半透明毛玻璃目标区域", "Shows a translucent native preview frame before releasing the mouse"),
            trailing: prevSw
        )

        let bottomSeg = makeEqualSegmentedControl(
            labels: [L10n.tr("下半屏", "Bottom Half"), L10n.tr("三等分 1/3", "Thirds")],
            segmentWidth: 108,
            action: #selector(bottomEdgeModeChanged(_:))
        )
        bottomEdgeSegmented = bottomSeg
        let bottomRow = makeSettingRow(
            title: L10n.tr("底部边缘触发动作", "Bottom Edge Behavior"),
            subtitle: L10n.tr("拖至屏幕底边时吸附为下半屏或左/中/右三分屏", "Choose whether dragging to the bottom edge snaps to bottom half or thirds"),
            trailing: bottomSeg
        )

        addFullWidth(makeSectionGroup(
            title: L10n.tr("拖拽吸附", "Drag-to-Snap"),
            rows: [dragRow, prevRow, bottomRow]
        ), to: stack)

        // Live Gap Diagram + Sliders
        let diagram = GapPreviewDiagramView()
        gapDiagramView = diagram
        let diagramRow = NSView()
        diagramRow.translatesAutoresizingMaskIntoConstraints = false
        diagram.translatesAutoresizingMaskIntoConstraints = false
        diagramRow.addSubview(diagram)
        NSLayoutConstraint.activate([
            diagramRow.heightAnchor.constraint(equalToConstant: 112),
            diagram.centerXAnchor.constraint(equalTo: diagramRow.centerXAnchor),
            diagram.centerYAnchor.constraint(equalTo: diagramRow.centerYAnchor),
            diagram.widthAnchor.constraint(equalToConstant: 240),
            diagram.heightAnchor.constraint(equalToConstant: 86)
        ])

        let (outerSlider, outerValLbl, outerControl) = makeGapSliderControl(action: #selector(outerPaddingChanged(_:)))
        outerPaddingSlider = outerSlider
        outerPaddingValueLabel = outerValLbl
        let outerRow = makeSettingRow(
            title: L10n.tr("屏幕外边距 (Outer Padding)", "Outer Screen Padding"),
            subtitle: L10n.tr("窗口与屏幕四周边缘的呼吸留白（0–24 pt）", "Margin between snapped windows and display edges (0–24 pt)"),
            trailing: outerControl
        )

        let (innerSlider, innerValLbl, innerControl) = makeGapSliderControl(action: #selector(innerGapChanged(_:)))
        innerGapSlider = innerSlider
        innerGapValueLabel = innerValLbl
        let innerRow = makeSettingRow(
            title: L10n.tr("窗口间隙 (Inner Gap)", "Inter-Window Gap"),
            subtitle: L10n.tr("相邻分屏窗口之间的缝隙宽度（0–24 pt）", "Spacing between adjacent tiled windows (0–24 pt)"),
            trailing: innerControl
        )

        let ignoreMaxSw = makeSwitch(action: #selector(toggleIgnoreMaxPadding(_:)))
        ignoreMaxPaddingSwitch = ignoreMaxSw
        let ignoreMaxRow = makeSettingRow(
            title: L10n.tr("最大化时忽略外边距", "Ignore Outer Padding When Maximized"),
            subtitle: L10n.tr("执行「最大化」时铺满整个可用桌面区域", "Fill the entire visible display area when maximizing a window"),
            trailing: ignoreMaxSw
        )

        addFullWidth(makeSectionGroup(
            title: L10n.tr("窗口边距与间隙", "Window Margins & Gaps"),
            rows: [diagramRow, outerRow, innerRow, ignoreMaxRow]
        ), to: stack)

        return stack
    }

    // MARK: - Pane 4: Exclusions & Privacy

    private func buildExclusionsAndPrivacyPane() -> NSView {
        let stack = makePaneStack()

        // Accessibility Permission
        let axPill = PermissionStatusPill()
        axPermPill = axPill
        let axBtn = makeCompactButton(title: L10n.tr("前往授权", "Grant Access")) { [weak self] in
            if !PermissionManager.hasAccessibilityPermission {
                _ = PermissionManager.requestAccessibilityPermission()
                PermissionManager.openAccessibilitySettings()
            } else {
                PermissionManager.openAccessibilitySettings()
            }
            self?.refreshPrivacyUI()
        }
        axPermButton = axBtn
        let axRow = makeSettingRow(
            title: L10n.tr("辅助功能 (Accessibility)", "Accessibility"),
            subtitle: L10n.tr("必需权限：用于操控窗口位置/尺寸及监听拖拽贴边", "Required: controls window geometry and drag-to-edge detection"),
            trailing: makeHorizontalPair([axPill, axBtn], spacing: 8)
        )

        addFullWidth(makeSectionGroup(
            title: L10n.tr("系统权限", "System Permissions"),
            rows: [axRow]
        ), to: stack)

        // Excluded Apps
        let addRunningBtn = makeCompactButton(title: L10n.tr("添加运行中应用…", "Add Running App…")) { [weak self] in
            self?.showRunningAppsMenu()
        }
        let browseBtn = makeCompactButton(title: L10n.tr("浏览选择…", "Browse…")) { [weak self] in
            self?.browseAndExcludeApp()
        }
        let headerRow = makeSettingRow(
            title: L10n.tr("忽略以下应用", "Ignore These Applications"),
            subtitle: L10n.tr("排除列表中的应用不会响应快捷键分屏或拖拽贴边吸附", "Apps listed here are skipped by both shortcuts and drag-to-snap"),
            trailing: makeHorizontalPair([addRunningBtn, browseBtn], spacing: 6)
        )

        let listHost = NSStackView()
        listHost.orientation = .vertical
        listHost.alignment = .leading
        listHost.spacing = 0
        listHost.translatesAutoresizingMaskIntoConstraints = false
        excludedListHost = listHost

        addFullWidth(makeSectionGroup(
            title: L10n.tr("应用黑名单", "Excluded Applications"),
            rows: [headerRow, listHost]
        ), to: stack)

        // About card
        let githubBtn = makeCompactButton(title: "GitHub") {
            if let url = URL(string: "https://github.com/pikecode/LumiSnap") {
                NSWorkspace.shared.open(url)
            }
        }
        let aboutRow = makeSettingRow(
            title: "LumiSnap · MIT Open Source",
            subtitle: L10n.tr("原生 Swift + AppKit，零第三方依赖，不采集任何隐私数据", "Native Swift & AppKit, zero third-party dependencies, 100% offline"),
            trailing: githubBtn
        )
        addFullWidth(makeSectionGroup(
            title: L10n.tr("关于", "About"),
            rows: [aboutRow]
        ), to: stack)

        return stack
    }

    // MARK: - Refresh UI State

    private func refreshAllUI() {
        refreshSidebarAlertDots()
        refreshGeneralUI()
        refreshShortcutsUI()
        refreshSnapAndGapsUI()
        refreshPrivacyUI()
    }

    private func refreshSidebarAlertDots() {
        sidebarRows[.shortcuts]?.alertColor = GlobalHotkeyManager.shared.failedActions.isEmpty ? nil : .systemRed
        sidebarRows[.exclusionsAndPrivacy]?.alertColor = PermissionManager.hasAccessibilityPermission ? nil : .systemOrange
    }

    private func refreshGeneralUI() {
        launchAtLoginSwitch?.state = LaunchAtLoginManager.isEnabled ? .on : .off
        launchSubtitleLabel?.stringValue = LaunchAtLoginManager.statusDescription
        if let idx = AppLanguage.allCases.firstIndex(of: settings.appLanguage) {
            languagePopup?.selectItem(at: idx)
        }
        cycleSwitch?.state = settings.cycleOnRepeatedShortcut ? .on : .off
        hudSwitch?.state = settings.showHUDFeedback ? .on : .off
    }

    private func refreshShortcutsUI() {
        let failed = GlobalHotkeyManager.shared.failedActions
        for action in SnapAction.allCases {
            let combo = settings.combo(for: action)
            let isRec = (recordingAction == action)
            let text: String
            if isRec {
                text = L10n.tr("请按组合键…", "Type shortcut…")
            } else if let combo {
                text = combo.displayString
            } else {
                text = L10n.tr("未设置", "Not Set")
            }
            shortcutButtons[action]?.configure(text: text, isRecording: isRec, isEmpty: combo == nil && !isRec)
            shortcutClearButtons[action]?.isEnabled = (combo != nil)
            shortcutClearButtons[action]?.alphaValue = (combo != nil) ? 1.0 : 0.28
            conflictBadges[action]?.isHidden = !failed.contains(action)
        }
    }

    private func refreshSnapAndGapsUI() {
        dragSnapSwitch?.state = settings.dragSnapEnabled ? .on : .off
        previewSwitch?.state = settings.showSnapPreview ? .on : .off
        previewSwitch?.isEnabled = settings.dragSnapEnabled
        bottomEdgeSegmented?.selectedSegment = (settings.bottomEdgeMode == .bottomHalf) ? 0 : 1
        bottomEdgeSegmented?.isEnabled = settings.dragSnapEnabled

        outerPaddingSlider?.doubleValue = Double(settings.outerPadding)
        outerPaddingValueLabel?.stringValue = "\(Int(settings.outerPadding)) pt"
        innerGapSlider?.doubleValue = Double(settings.innerGap)
        innerGapValueLabel?.stringValue = "\(Int(settings.innerGap)) pt"
        ignoreMaxPaddingSwitch?.state = settings.ignoreOuterPaddingWhenMaximized ? .on : .off

        gapDiagramView?.update(outerPadding: settings.outerPadding, innerGap: settings.innerGap)
    }

    private func refreshPrivacyUI() {
        let hasAX = PermissionManager.hasAccessibilityPermission
        axPermPill?.update(
            state: hasAX ? .granted : .required,
            text: hasAX ? L10n.tr("已授权", "Granted") : L10n.tr("未授权", "Required")
        )
        axPermButton?.title = hasAX ? L10n.tr("系统设置", "Settings") : L10n.tr("前往授权", "Grant Access")

        rebuildExcludedAppsList()
    }

    private func rebuildExcludedAppsList() {
        guard let host = excludedListHost else { return }
        for v in host.arrangedSubviews {
            host.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        let apps = settings.excludedApps
        if apps.isEmpty {
            let emptyRow = NSView()
            emptyRow.translatesAutoresizingMaskIntoConstraints = false
            let lbl = NSTextField(labelWithString: L10n.tr(
                "尚未排除任何应用。点击上方按钮添加需要跳过分屏的窗口或全屏游戏。",
                "No excluded apps yet. Add apps above to skip snapping for specific windows or games."
            ))
            lbl.font = NSFont.systemFont(ofSize: 12)
            lbl.textColor = .tertiaryLabelColor
            lbl.translatesAutoresizingMaskIntoConstraints = false
            emptyRow.addSubview(lbl)
            NSLayoutConstraint.activate([
                emptyRow.heightAnchor.constraint(equalToConstant: 44),
                lbl.leadingAnchor.constraint(equalTo: emptyRow.leadingAnchor, constant: 14),
                lbl.trailingAnchor.constraint(lessThanOrEqualTo: emptyRow.trailingAnchor, constant: -14),
                lbl.centerYAnchor.constraint(equalTo: emptyRow.centerYAnchor)
            ])
            host.addArrangedSubview(emptyRow)
            emptyRow.widthAnchor.constraint(equalTo: host.widthAnchor).isActive = true
            return
        }

        for (index, entry) in apps.enumerated() {
            if index > 0 {
                let sep = makeInnerDivider()
                host.addArrangedSubview(sep)
                sep.widthAnchor.constraint(equalTo: host.widthAnchor).isActive = true
            }
            let row = makeExcludedAppRow(entry)
            host.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: host.widthAnchor).isActive = true
        }
    }

    private func makeExcludedAppRow(_ entry: ExcludedAppEntry) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: entry.bundleIdentifier) {
            iconView.image = NSWorkspace.shared.icon(forFile: appURL.path)
        } else {
            iconView.image = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)
            iconView.contentTintColor = .secondaryLabelColor
        }
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let textStack = NSStackView()
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1
        textStack.translatesAutoresizingMaskIntoConstraints = false

        let nameLbl = NSTextField(labelWithString: entry.displayName)
        nameLbl.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        nameLbl.textColor = .labelColor
        textStack.addArrangedSubview(nameLbl)

        let idLbl = NSTextField(labelWithString: entry.bundleIdentifier)
        idLbl.font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
        idLbl.textColor = .secondaryLabelColor
        textStack.addArrangedSubview(idLbl)

        let removeBtn = makeCompactButton(title: L10n.tr("移除", "Remove")) { [weak self] in
            self?.settings.removeExcludedApp(bundleIdentifier: entry.bundleIdentifier)
            self?.rebuildExcludedAppsList()
        }
        removeBtn.translatesAutoresizingMaskIntoConstraints = false

        row.addSubview(iconView)
        row.addSubview(textStack)
        row.addSubview(removeBtn)

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 48),

            iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            iconView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 24),
            iconView.heightAnchor.constraint(equalToConstant: 24),

            textStack.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: removeBtn.leadingAnchor, constant: -12),
            textStack.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            removeBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            removeBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])

        return row
    }

    // MARK: - Actions

    @objc private func toggleLaunchAtLogin(_ sender: NSSwitch) {
        let wantOn = (sender.state == .on)
        if let err = LaunchAtLoginManager.setEnabled(wantOn) {
            FloatingHUDToast.show(
                L10n.tr("设置开机自启失败：\(err.localizedDescription)", "Launch at login failed: \(err.localizedDescription)"),
                icon: "exclamationmark.triangle.fill",
                tint: .systemOrange,
                duration: 2.6
            )
        }
        refreshGeneralUI()
    }

    @objc private func languageChanged(_ sender: NSPopUpButton) {
        let idx = sender.indexOfSelectedItem
        guard idx >= 0 && idx < AppLanguage.allCases.count else { return }
        settings.appLanguage = AppLanguage.allCases[idx]
        let current = selectedPane
        buildShellUI()
        selectPane(current)
    }

    @objc private func toggleCycleShortcut(_ sender: NSSwitch) {
        settings.cycleOnRepeatedShortcut = (sender.state == .on)
    }

    @objc private func toggleHUDFeedback(_ sender: NSSwitch) {
        settings.showHUDFeedback = (sender.state == .on)
    }

    @objc private func toggleDragSnap(_ sender: NSSwitch) {
        settings.dragSnapEnabled = (sender.state == .on)
        refreshSnapAndGapsUI()
    }

    @objc private func toggleSnapPreview(_ sender: NSSwitch) {
        settings.showSnapPreview = (sender.state == .on)
    }

    @objc private func bottomEdgeModeChanged(_ sender: NSSegmentedControl) {
        settings.bottomEdgeMode = (sender.selectedSegment == 0) ? .bottomHalf : .thirds
    }

    @objc private func outerPaddingChanged(_ sender: NSSlider) {
        settings.outerPadding = CGFloat(sender.doubleValue.rounded())
        refreshSnapAndGapsUI()
    }

    @objc private func innerGapChanged(_ sender: NSSlider) {
        settings.innerGap = CGFloat(sender.doubleValue.rounded())
        refreshSnapAndGapsUI()
    }

    @objc private func toggleIgnoreMaxPadding(_ sender: NSSwitch) {
        settings.ignoreOuterPaddingWhenMaximized = (sender.state == .on)
    }

    // MARK: - Shortcut Recording

    private func beginRecording(for action: SnapAction) {
        if recordingAction == action {
            cancelShortcutRecording()
            return
        }
        cancelShortcutRecording()
        recordingAction = action
        GlobalHotkeyManager.shared.suspend()
        refreshShortcutsUI()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let target = self.recordingAction else { return event }
            if event.keyCode == 53 { // ESC
                self.cancelShortcutRecording()
                return nil
            }
            if let combo = KeyCombo.from(event: event) {
                self.settings.setCombo(combo, for: target)
                self.cancelShortcutRecording()
                return nil
            }
            NSSound.beep()
            return nil
        }
    }

    private func cancelShortcutRecording() {
        let wasRecording = (recordingAction != nil)
        recordingAction = nil
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        if wasRecording {
            GlobalHotkeyManager.shared.resume()
            refreshShortcutsUI()
        }
    }

    private func clearShortcut(for action: SnapAction) {
        cancelShortcutRecording()
        settings.setCombo(nil, for: action)
        refreshShortcutsUI()
    }

    private func resetShortcuts() {
        cancelShortcutRecording()
        settings.resetShortcutsToDefault()
        refreshShortcutsUI()
    }

    // MARK: - Excluded Apps Pickers

    private func showRunningAppsMenu() {
        let menu = NSMenu()
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .filter { $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .filter { !settings.isExcluded(bundleIdentifier: $0.bundleIdentifier) }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }

        if running.isEmpty {
            let empty = NSMenuItem(title: L10n.tr("没有可添加的运行中应用", "No available running apps"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for app in running {
                guard let bid = app.bundleIdentifier else { continue }
                let name = app.localizedName ?? bid
                let item = NSMenuItem(title: name, action: #selector(excludeFromRunningMenu(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = ExcludedAppEntry(bundleIdentifier: bid, displayName: name)
                if let icon = app.icon {
                    let resized = icon.copy() as? NSImage
                    resized?.size = NSSize(width: 16, height: 16)
                    item.image = resized
                }
                menu.addItem(item)
            }
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func excludeFromRunningMenu(_ sender: NSMenuItem) {
        guard let entry = sender.representedObject as? ExcludedAppEntry else { return }
        settings.addExcludedApp(bundleIdentifier: entry.bundleIdentifier, displayName: entry.displayName)
        rebuildExcludedAppsList()
    }

    private func browseAndExcludeApp() {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("选择要排除的应用", "Choose Application to Exclude")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        guard let win = window else { return }
        panel.beginSheetModal(for: win) { [weak self] response in
            guard response == .OK else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                for url in panel.urls {
                    if let bundle = Bundle(url: url), let bid = bundle.bundleIdentifier {
                        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                            ?? url.deletingPathExtension().lastPathComponent
                        self.settings.addExcludedApp(bundleIdentifier: bid, displayName: name)
                    }
                }
                self.rebuildExcludedAppsList()
            }
        }
    }

    // MARK: - Apple Grouped Inset Form Builders

    private func makePaneStack() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 22, bottom: 26, right: 22)
        return stack
    }

    private func addFullWidth(_ view: NSView, to stack: NSStackView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(view)
        let inset = stack.edgeInsets.left + stack.edgeInsets.right
        view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -inset).isActive = true
    }

    private func makeSectionGroup(title: String, rows: [NSView]) -> NSView {
        let wrapper = NSStackView()
        wrapper.orientation = .vertical
        wrapper.alignment = .leading
        wrapper.spacing = 7
        wrapper.translatesAutoresizingMaskIntoConstraints = false

        let titleLbl = NSTextField(labelWithString: title)
        titleLbl.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        titleLbl.textColor = .secondaryLabelColor
        wrapper.addArrangedSubview(titleLbl)

        let card = DynamicSurfaceView(
            background: { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return isDark
                    ? NSColor.white.withAlphaComponent(0.048)
                    : NSColor.controlBackgroundColor
            },
            border: { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return NSColor.labelColor.withAlphaComponent(isDark ? 0.11 : 0.08)
            },
            borderWidth: 0.8,
            cornerRadius: 10
        )
        card.translatesAutoresizingMaskIntoConstraints = false

        let cardStack = NSStackView()
        cardStack.orientation = .vertical
        cardStack.alignment = .leading
        cardStack.spacing = 0
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(cardStack)
        pinEdges(cardStack, to: card)

        for (index, row) in rows.enumerated() {
            if index > 0 {
                let sep = makeInnerDivider()
                cardStack.addArrangedSubview(sep)
                sep.widthAnchor.constraint(equalTo: cardStack.widthAnchor).isActive = true
            }
            cardStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: cardStack.widthAnchor).isActive = true
        }

        wrapper.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: wrapper.widthAnchor).isActive = true
        return wrapper
    }

    private func makeInnerDivider() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        let line = DynamicSurfaceView(background: { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor.labelColor.withAlphaComponent(isDark ? 0.09 : 0.07)
        })
        line.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(line)
        NSLayoutConstraint.activate([
            container.heightAnchor.constraint(equalToConstant: 1),
            line.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            line.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            line.topAnchor.constraint(equalTo: container.topAnchor),
            line.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }

    private func makeSettingRow(title: String, subtitle: String? = nil, trailing: NSView) -> NSView {
        makeSettingRowWithSubtitleRef(title: title, subtitle: subtitle, trailing: trailing).0
    }

    private func makeSettingRowWithSubtitleRef(
        title: String,
        subtitle: String?,
        trailing: NSView
    ) -> (NSView, NSTextField?) {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let textStack = NSStackView()
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let tLbl = NSTextField(labelWithString: title)
        tLbl.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        tLbl.textColor = .labelColor
        tLbl.lineBreakMode = .byTruncatingTail
        tLbl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textStack.addArrangedSubview(tLbl)

        var subRef: NSTextField?
        if let subtitle {
            let sLbl = NSTextField(labelWithString: subtitle)
            sLbl.font = NSFont.systemFont(ofSize: 11)
            sLbl.textColor = .secondaryLabelColor
            sLbl.lineBreakMode = .byTruncatingTail
            sLbl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            textStack.addArrangedSubview(sLbl)
            subRef = sLbl
        }

        trailing.translatesAutoresizingMaskIntoConstraints = false
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        trailing.setContentCompressionResistancePriority(.required, for: .horizontal)

        row.addSubview(textStack)
        row.addSubview(trailing)

        let minH: CGFloat = (subtitle == nil) ? 42 : 52
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: minH),

            textStack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: trailing.leadingAnchor, constant: -16),
            textStack.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor, constant: 9),
            textStack.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor, constant: -9),
            textStack.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            trailing.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            trailing.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])

        return (row, subRef)
    }

    private func makeIconSettingRow(symbol: String, title: String, trailing: NSView) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13.5, weight: .medium)) {
            iconView.image = sym
        }
        iconView.contentTintColor = .secondaryLabelColor
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let tLbl = NSTextField(labelWithString: title)
        tLbl.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        tLbl.textColor = .labelColor
        tLbl.lineBreakMode = .byTruncatingTail
        tLbl.translatesAutoresizingMaskIntoConstraints = false
        tLbl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        trailing.translatesAutoresizingMaskIntoConstraints = false
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        trailing.setContentCompressionResistancePriority(.required, for: .horizontal)

        row.addSubview(iconView)
        row.addSubview(tLbl)
        row.addSubview(trailing)

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 42),

            iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            iconView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            tLbl.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            tLbl.trailingAnchor.constraint(lessThanOrEqualTo: trailing.leadingAnchor, constant: -14),
            tLbl.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            trailing.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            trailing.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])

        return row
    }

    private func makeGapSliderControl(action: Selector) -> (NSSlider, NSTextField, NSView) {
        let slider = NSSlider(value: 0, minValue: 0, maxValue: 24, target: self, action: action)
        slider.numberOfTickMarks = 7
        slider.allowsTickMarkValuesOnly = false
        slider.isContinuous = true
        slider.controlSize = .small
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.widthAnchor.constraint(equalToConstant: 136).isActive = true

        let valueLabel = NSTextField(labelWithString: "0 pt")
        valueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        valueLabel.widthAnchor.constraint(equalToConstant: 40).isActive = true

        let pair = makeHorizontalPair([slider, valueLabel], spacing: 8)
        return (slider, valueLabel, pair)
    }

    private func makeEqualSegmentedControl(labels: [String], segmentWidth: CGFloat, action: Selector) -> NSSegmentedControl {
        let seg = NSSegmentedControl(labels: labels, trackingMode: .selectOne, target: self, action: action)
        seg.segmentStyle = .rounded
        seg.controlSize = .regular
        for i in 0..<labels.count {
            seg.setWidth(segmentWidth, forSegment: i)
        }
        return seg
    }

    private func makeSwitch(action: Selector) -> NSSwitch {
        let sw = NSSwitch()
        sw.controlSize = .small
        sw.target = self
        sw.action = action
        return sw
    }

    private func makeCompactButton(title: String, action: @escaping () -> Void) -> SettingsActionButton {
        let btn = SettingsActionButton()
        btn.title = title
        btn.bezelStyle = .rounded
        btn.controlSize = .small
        btn.onClick = action
        return btn
    }

    private func makeIconClearButton(tooltip: String, action: @escaping () -> Void) -> SettingsActionButton {
        let btn = SettingsActionButton()
        btn.isBordered = false
        btn.title = ""
        btn.toolTip = tooltip
        btn.setAccessibilityLabel(tooltip)
        if let img = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: tooltip)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular)) {
            btn.image = img
        }
        btn.contentTintColor = .tertiaryLabelColor
        btn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 18),
            btn.heightAnchor.constraint(equalToConstant: 18)
        ])
        btn.onClick = action
        return btn
    }

    private func makeConflictBadge() -> NSView {
        let pill = DynamicSurfaceView(
            background: { _ in NSColor.systemRed.withAlphaComponent(0.14) },
            border: { _ in NSColor.systemRed.withAlphaComponent(0.32) },
            borderWidth: 0.6,
            cornerRadius: 9
        )
        pill.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 2, left: 7, bottom: 2, right: 7)
        stack.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(stack)
        pinEdges(stack, to: pill)

        if let sym = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold)) {
            let iv = NSImageView(image: sym)
            iv.contentTintColor = .systemRed
            stack.addArrangedSubview(iv)
        }
        let lbl = NSTextField(labelWithString: L10n.tr("已被占用", "In Use"))
        lbl.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        lbl.textColor = .systemRed
        stack.addArrangedSubview(lbl)
        return pill
    }

    private func makeHorizontalPair(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = .horizontal
        s.alignment = .centerY
        s.spacing = spacing
        return s
    }

    private func pinEdges(_ child: NSView, to parent: NSView) {
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        ])
    }
}

// MARK: - Apple HIG Support Views

private final class SettingsPanelWindow: NSWindow {
    var onSelectPaneIndex: ((Int) -> Void)?
    var onEscapePressed: (() -> Bool)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, let ch = event.charactersIgnoringModifiers, let digit = Int(ch), digit >= 1 && digit <= 4 {
            onSelectPaneIndex?(digit - 1)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if onEscapePressed?() == true { return }
        close()
    }
}

private final class SettingsActionButton: NSButton {
    var onClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        target = self
        action = #selector(handleClick)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleClick() {
        onClick?()
    }
}

/// Layer-backed NSView that automatically re-evaluates dynamic NSColors when macOS switches Light/Dark mode.
private final class DynamicSurfaceView: NSView {
    private let backgroundProvider: (NSAppearance) -> NSColor
    private let borderProvider: ((NSAppearance) -> NSColor)?
    private let borderWidthValue: CGFloat
    private let cornerRadiusValue: CGFloat

    override var wantsUpdateLayer: Bool { true }

    init(
        background: @escaping (NSAppearance) -> NSColor,
        border: ((NSAppearance) -> NSColor)? = nil,
        borderWidth: CGFloat = 0,
        cornerRadius: CGFloat = 0
    ) {
        self.backgroundProvider = background
        self.borderProvider = border
        self.borderWidthValue = borderWidth
        self.cornerRadiusValue = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateLayer() {
        let appearance = effectiveAppearance
        appearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = backgroundProvider(appearance).cgColor
            layer?.cornerRadius = cornerRadiusValue
            if let borderProvider {
                layer?.borderColor = borderProvider(appearance).cgColor
                layer?.borderWidth = borderWidthValue
            }
        }
    }
}

/// Interactive miniature desktop diagram illustrating outer padding and inner gap live.
private final class GapPreviewDiagramView: NSView {
    private var outerPadding: CGFloat = 0
    private var innerGap: CGFloat = 0

    func update(outerPadding: CGFloat, innerGap: CGFloat) {
        self.outerPadding = outerPadding
        self.innerGap = innerGap
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let frameRect = bounds.insetBy(dx: 1, dy: 1)

        // Screen bezel backdrop
        let bezelPath = NSBezierPath(roundedRect: frameRect, xRadius: 8, yRadius: 8)
        (isDark ? NSColor.white.withAlphaComponent(0.06) : NSColor.black.withAlphaComponent(0.05)).setFill()
        bezelPath.fill()
        NSColor.labelColor.withAlphaComponent(isDark ? 0.18 : 0.14).setStroke()
        bezelPath.lineWidth = 1
        bezelPath.stroke()

        // Scale 0..24pt smoothly into miniature diagram (0..12pt visual padding/gap)
        let pad = (outerPadding / 24.0) * 11.0 + 3.0
        let gap = (innerGap / 24.0) * 10.0 + 1.5
        let usable = frameRect.insetBy(dx: pad, dy: pad)
        guard usable.width > 20, usable.height > 20 else { return }

        let leftW = (usable.width - gap) * 0.5
        let rightW = usable.width - gap - leftW
        let rightH = (usable.height - gap) * 0.5

        let leftTile = NSRect(x: usable.minX, y: usable.minY, width: leftW, height: usable.height)
        let topRightTile = NSRect(x: usable.minX + leftW + gap, y: usable.minY + rightH + gap, width: rightW, height: rightH)
        let bottomRightTile = NSRect(x: usable.minX + leftW + gap, y: usable.minY, width: rightW, height: rightH)

        let tileFill = NSColor.controlAccentColor.withAlphaComponent(isDark ? 0.34 : 0.22)
        let tileStroke = NSColor.controlAccentColor.withAlphaComponent(isDark ? 0.85 : 0.70)

        for tile in [leftTile, topRightTile, bottomRightTile] {
            let p = NSBezierPath(roundedRect: tile, xRadius: 4, yRadius: 4)
            tileFill.setFill()
            p.fill()
            tileStroke.setStroke()
            p.lineWidth = 1
            p.stroke()
        }
    }
}

private final class SidebarTabRowView: NSView {
    var onClick: (() -> Void)?
    var isSelected = false {
        didSet { updateVisualState() }
    }
    var alertColor: NSColor? {
        didSet { updateAlertDot() }
    }

    private var isHovered = false
    private var trackingArea: NSTrackingArea?
    private let badgeView = NSView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let alertDot = NSView()

    override var wantsUpdateLayer: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    init(title: String, symbolName: String, badgeColor: NSColor) {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        badgeView.wantsLayer = true
        badgeView.layer?.backgroundColor = badgeColor.cgColor
        badgeView.layer?.cornerRadius = 5.5
        badgeView.translatesAutoresizingMaskIntoConstraints = false

        if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: title)?
            .withSymbolConfiguration(.init(pointSize: 11.5, weight: .semibold)) {
            let iv = NSImageView(image: sym)
            iv.contentTintColor = .white
            iv.translatesAutoresizingMaskIntoConstraints = false
            badgeView.addSubview(iv)
            NSLayoutConstraint.activate([
                iv.centerXAnchor.constraint(equalTo: badgeView.centerXAnchor),
                iv.centerYAnchor.constraint(equalTo: badgeView.centerYAnchor)
            ])
        }

        titleLabel.stringValue = title
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        titleLabel.textColor = .labelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        alertDot.wantsLayer = true
        alertDot.layer?.cornerRadius = 3.5
        alertDot.isHidden = true
        alertDot.translatesAutoresizingMaskIntoConstraints = false

        addSubview(badgeView)
        addSubview(titleLabel)
        addSubview(alertDot)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 34),

            badgeView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            badgeView.centerYAnchor.constraint(equalTo: centerYAnchor),
            badgeView.widthAnchor.constraint(equalToConstant: 22),
            badgeView.heightAnchor.constraint(equalToConstant: 22),

            titleLabel.leadingAnchor.constraint(equalTo: badgeView.trailingAnchor, constant: 9),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: alertDot.leadingAnchor, constant: -6),

            alertDot.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            alertDot.centerYAnchor.constraint(equalTo: centerYAnchor),
            alertDot.widthAnchor.constraint(equalToConstant: 7),
            alertDot.heightAnchor.constraint(equalToConstant: 7)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = trackingArea { removeTrackingArea(t) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateVisualState()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateVisualState()
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.cornerRadius = 7
            if isSelected {
                layer?.backgroundColor = NSColor.controlAccentColor.cgColor
                badgeView.layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
                badgeView.layer?.borderWidth = 0.6
            } else if isHovered {
                layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
                badgeView.layer?.borderWidth = 0
            } else {
                layer?.backgroundColor = NSColor.clear.cgColor
                badgeView.layer?.borderWidth = 0
            }
            if let c = alertColor {
                alertDot.layer?.backgroundColor = (isSelected ? NSColor.white : c).cgColor
            }
        }
    }

    private func updateVisualState() {
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: isSelected ? .medium : .regular)
        titleLabel.textColor = isSelected ? .white : .labelColor
        needsDisplay = true
    }

    private func updateAlertDot() {
        alertDot.isHidden = (alertColor == nil)
        needsDisplay = true
    }
}

private final class KeycapRecorderButton: NSView {
    var onClick: (() -> Void)?

    private let label = NSTextField(labelWithString: "")
    private var isRecordingState = false
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    override var wantsUpdateLayer: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        label.alignment = .center
        label.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            widthAnchor.constraint(equalToConstant: 118),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(text: String, isRecording: Bool, isEmpty: Bool) {
        self.isRecordingState = isRecording
        label.stringValue = text
        label.font = isRecording
            ? NSFont.systemFont(ofSize: 11.5, weight: .medium)
            : (isEmpty ? NSFont.systemFont(ofSize: 11.5, weight: .regular) : NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold))
        label.textColor = isRecording ? .controlAccentColor : (isEmpty ? .tertiaryLabelColor : .labelColor)
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = trackingArea { removeTrackingArea(t) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.cornerRadius = 6
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if isRecordingState {
                layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor
                layer?.borderColor = NSColor.controlAccentColor.cgColor
                layer?.borderWidth = 1.5
            } else {
                let baseBg = isDark
                    ? NSColor.white.withAlphaComponent(isHovered ? 0.12 : 0.075)
                    : (isHovered ? NSColor.white : NSColor.controlBackgroundColor)
                layer?.backgroundColor = baseBg.cgColor
                layer?.borderColor = NSColor.labelColor.withAlphaComponent(
                    isDark ? (isHovered ? 0.28 : 0.16) : (isHovered ? 0.22 : 0.13)
                ).cgColor
                layer?.borderWidth = 0.8
            }
        }
    }
}

private final class PermissionStatusPill: NSView {
    enum State {
        case granted
        case required
    }

    private var currentState: State = .required
    private let iconView = NSImageView()
    private let textLabel = NSTextField(labelWithString: "")

    override var wantsUpdateLayer: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        iconView.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(iconView)

        textLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        stack.addArrangedSubview(textLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(state: State, text: String) {
        currentState = state
        textLabel.stringValue = text
        let symbol = (state == .granted) ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
        let tint: NSColor = (state == .granted) ? .systemGreen : .systemOrange
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
        iconView.contentTintColor = tint
        textLabel.textColor = tint
        needsDisplay = true
    }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.cornerRadius = 10
            let bg: NSColor = (currentState == .granted)
                ? NSColor.systemGreen.withAlphaComponent(0.14)
                : NSColor.systemOrange.withAlphaComponent(0.16)
            layer?.backgroundColor = bg.cgColor
        }
    }
}

private final class SettingsFlippedView: NSView {
    override var isFlipped: Bool { true }
}
