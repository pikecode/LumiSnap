import Foundation
import AppKit
import LumiSnapCore

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    public let statusMenu = NSMenu()
    // Match the app icon's three panes, with a two-pane fallback on macOS 14.
    private static let appSymbol: String = {
        let panes = "inset.filled.lefthalf.topright.bottomright.rectangle"
        return NSImage(systemSymbolName: panes, accessibilityDescription: nil) == nil ? "rectangle.split.2x1" : panes
    }()

    public func applicationDidFinishLaunching(_ notification: Notification) {
        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                FloatingHUDToast.show(
                    L10n.tr("LumiSnap 已在后台运行，请查看顶部菜单栏图标", "LumiSnap is already running in the menu bar"),
                    icon: "info.circle.fill",
                    duration: 2.2
                )
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                    NSApp.terminate(nil)
                }
                return
            }
        }

        L10n.currentLanguage = AppSettingsStore.shared.appLanguage

        NSApp.setActivationPolicy(.accessory)
        setupMainMenu()
        setupStatusBar()
        setupHotkeys()
        DragSnapMonitor.shared.start()

        let failed = GlobalHotkeyManager.shared.failedActions
        if !PermissionManager.hasAccessibilityPermission {
            FloatingHUDToast.show(
                L10n.tr("请授予 LumiSnap 辅助功能权限以启用分屏", "Grant Accessibility access in Settings to enable snapping"),
                icon: "hand.raised.fill",
                tint: .systemOrange,
                duration: 3.4
            )
            PermissionManager.ensureAccessibilityPermissionWithAlert()
        } else if !failed.isEmpty {
            let names = failed.compactMap { AppSettingsStore.shared.combo(for: $0)?.displayString }.sorted().joined(separator: "、")
            FloatingHUDToast.show(
                L10n.tr("快捷键 \(names) 已被占用，请在设置中修改", "Shortcut \(names) is in use—change it in Settings"),
                icon: "exclamationmark.triangle.fill",
                tint: .systemOrange,
                duration: 3.6
            )
        } else {
            FloatingHUDToast.show(
                L10n.tr("LumiSnap v\(UpdateChecker.currentVersion) 已就绪", "LumiSnap v\(UpdateChecker.currentVersion) Ready"),
                icon: Self.appSymbol,
                duration: 1.8
            )
        }
    }

    public func applicationWillTerminate(_ notification: Notification) {
        DragSnapMonitor.shared.stop()
    }

    public func setupMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L10n.tr("退出 LumiSnap", "Quit LumiSnap"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // Edit Menu (native ⌘C/V/X/A/Z/⇧⌘Z across all text fields)
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: L10n.tr("撤销", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: L10n.tr("重做", "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L10n.tr("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.tr("复制", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.tr("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.tr("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // Window Menu (native ⌘W / ⌘M)
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: L10n.tr("关闭窗口", "Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: L10n.tr("最小化", "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let img = NSImage(systemSymbolName: Self.appSymbol, accessibilityDescription: "LumiSnap")
            img?.isTemplate = true
            button.image = img
        }
        statusMenu.delegate = self
        statusItem.menu = statusMenu
        rebuildMenu()
    }

    public func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func menuIcon(_ symbolName: String, tint: NSColor? = nil) -> NSImage? {
        let cfg = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .regular)
        guard let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg) else {
            return nil
        }
        if let tint {
            let colored = base.withSymbolConfiguration(.init(paletteColors: [tint])) ?? base
            colored.isTemplate = false
            return colored
        }
        base.isTemplate = true
        return base
    }

    private func makeSnapMenuItem(for action: SnapAction) -> NSMenuItem {
        let item = NSMenuItem(title: action.title, action: #selector(triggerSnapFromMenu(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = action
        item.image = menuIcon(action.symbolName)
        if let combo = AppSettingsStore.shared.combo(for: action), !combo.menuKeyEquivalent.isEmpty {
            item.keyEquivalent = combo.menuKeyEquivalent
            item.keyEquivalentModifierMask = combo.menuModifierMask
        }
        return item
    }

    private func makeUtilityMenuItem(
        title: String,
        symbol: String? = nil,
        tint: NSColor? = nil,
        action: Selector? = nil,
        keyEquivalent: String = "",
        modifiers: NSEvent.ModifierFlags? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        if action != nil { item.target = self }
        if let symbol { item.image = menuIcon(symbol, tint: tint) }
        if let modifiers { item.keyEquivalentModifierMask = modifiers }
        return item
    }

    public func rebuildMenu() {
        let menu = statusMenu
        menu.removeAllItems()
        menu.minimumWidth = 256
        let store = AppSettingsStore.shared

        if !PermissionManager.hasAccessibilityPermission {
            menu.addItem(.sectionHeader(title: L10n.tr("权限提醒", "Permission Required")))
            menu.addItem(makeUtilityMenuItem(
                title: L10n.tr("授予辅助功能权限…", "Grant Accessibility Access…"),
                symbol: "exclamationmark.triangle.fill",
                tint: .systemOrange,
                action: #selector(requestAccessibilityAction)
            ))
            menu.addItem(.separator())
        }

        // Section 1: Quick Halves & Common
        menu.addItem(.sectionHeader(title: L10n.tr("快速分屏", "Quick Snap")))
        menu.addItem(makeSnapMenuItem(for: .leftHalf))
        menu.addItem(makeSnapMenuItem(for: .rightHalf))
        menu.addItem(makeSnapMenuItem(for: .topHalf))
        menu.addItem(makeSnapMenuItem(for: .bottomHalf))
        menu.addItem(.separator())
        menu.addItem(makeSnapMenuItem(for: .maximize))
        menu.addItem(makeSnapMenuItem(for: .almostMaximize))
        menu.addItem(makeSnapMenuItem(for: .center))
        menu.addItem(makeSnapMenuItem(for: .restore))

        menu.addItem(.separator())

        // Section 2: More Layouts & Custom Layouts
        menu.addItem(.sectionHeader(title: L10n.tr("更多布局", "More Layouts")))

        let quartersItem = makeUtilityMenuItem(title: L10n.tr("四分屏", "Quarters"), symbol: "square.grid.2x2")
        let quartersSub = NSMenu()
        for a in SnapAction.actions(in: .quarters) { quartersSub.addItem(makeSnapMenuItem(for: a)) }
        quartersItem.submenu = quartersSub
        menu.addItem(quartersItem)

        let thirdsItem = makeUtilityMenuItem(title: L10n.tr("三分屏", "Thirds"), symbol: "rectangle.split.3x1")
        let thirdsSub = NSMenu()
        for a in SnapAction.actions(in: .thirds) { thirdsSub.addItem(makeSnapMenuItem(for: a)) }
        thirdsItem.submenu = thirdsSub
        menu.addItem(thirdsItem)

        let displaysItem = makeUtilityMenuItem(title: L10n.tr("多显示器", "Multi-Display"), symbol: "display.2")
        let displaysSub = NSMenu()
        for a in SnapAction.actions(in: .multiDisplay) { displaysSub.addItem(makeSnapMenuItem(for: a)) }
        displaysItem.submenu = displaysSub
        menu.addItem(displaysItem)

        // Custom Layouts submenu
        let customItem = makeUtilityMenuItem(title: L10n.tr("自定义布局", "Custom Layouts"), symbol: "square.grid.3x2")
        let customSub = NSMenu()
        if let active = store.activeCustomLayout {
            customSub.addItem(.sectionHeader(title: active.name))
            for zone in active.zones {
                let zItem = NSMenuItem(title: "\(zone.name)  (\(zone.percentageSummary))", action: #selector(triggerCustomZoneFromMenu(_:)), keyEquivalent: "")
                zItem.target = self
                zItem.representedObject = zone
                zItem.image = menuIcon("rectangle.inset.filled")
                if let combo = zone.shortcut, !combo.menuKeyEquivalent.isEmpty {
                    zItem.keyEquivalent = combo.menuKeyEquivalent
                    zItem.keyEquivalentModifierMask = combo.menuModifierMask
                }
                customSub.addItem(zItem)
            }
            customSub.addItem(.separator())
        }
        customSub.addItem(.sectionHeader(title: L10n.tr("切换拖拽网格模板", "Switch Drag Grid Template")))
        for template in store.customLayouts {
            let tItem = NSMenuItem(title: template.name, action: #selector(selectActiveCustomLayoutFromMenu(_:)), keyEquivalent: "")
            tItem.target = self
            tItem.representedObject = template.id
            tItem.state = (template.id == store.activeCustomLayout?.id) ? .on : .off
            customSub.addItem(tItem)
        }
        customSub.addItem(.separator())
        customSub.addItem(makeUtilityMenuItem(
            title: L10n.tr("编辑自定义布局…", "Edit Custom Layouts…"),
            symbol: "slider.horizontal.3",
            action: #selector(openCustomLayoutsSettings)
        ))
        customItem.submenu = customSub
        menu.addItem(customItem)

        // Workspaces submenu
        let wsTitle = store.workspaces.isEmpty
            ? L10n.tr("工作区布局", "Workspaces")
            : L10n.tr("工作区布局 (\(store.workspaces.count))", "Workspaces (\(store.workspaces.count))")
        let wsItem = makeUtilityMenuItem(title: wsTitle, symbol: "macwindow.on.rectangle")
        let wsSub = NSMenu()
        if !store.workspaces.isEmpty {
            wsSub.addItem(.sectionHeader(title: L10n.tr("一键应用工作区", "Apply Workspace")))
            for ws in store.workspaces {
                let item = NSMenuItem(title: ws.name, action: #selector(triggerWorkspaceFromMenu(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = ws
                item.image = menuIcon(ws.symbolName)
                if let combo = ws.shortcut, !combo.menuKeyEquivalent.isEmpty {
                    item.keyEquivalent = combo.menuKeyEquivalent
                    item.keyEquivalentModifierMask = combo.menuModifierMask
                }
                wsSub.addItem(item)
            }
            wsSub.addItem(.separator())
        }
        wsSub.addItem(makeUtilityMenuItem(
            title: L10n.tr("从当前桌面创建工作区…", "Capture Current Desktop…"),
            symbol: "plus.rectangle.on.rectangle",
            action: #selector(captureDesktopWorkspaceAction)
        ))
        wsSub.addItem(makeUtilityMenuItem(
            title: L10n.tr("管理工作区…", "Manage Workspaces…"),
            symbol: "gearshape",
            action: #selector(openWorkspacesSettings)
        ))
        wsItem.submenu = wsSub
        menu.addItem(wsItem)

        menu.addItem(.separator())

        // Section 3: Quick Toggles
        let dragItem = makeUtilityMenuItem(
            title: L10n.tr("拖拽贴边吸附", "Drag-to-Edge Snap"),
            symbol: "cursorarrow.motionlines",
            action: #selector(toggleDragSnapAction)
        )
        dragItem.state = store.dragSnapEnabled ? .on : .off
        menu.addItem(dragItem)
        if let tiling = SystemTiling.current() {
            let conflict = !tiling.enabled.isEmpty
            menu.addItem(makeUtilityMenuItem(
                title: conflict
                    ? L10n.tr("系统平铺手势可能冲突…", "Possible Tiling Conflict…")
                    : L10n.tr("检查系统平铺设置…", "Check System Tiling…"),
                symbol: conflict ? "exclamationmark.triangle.fill" : "info.circle",
                tint: conflict ? .systemOrange : nil,
                action: #selector(checkSystemTiling)
            ))
        }

        let modDragItem = makeUtilityMenuItem(
            title: L10n.tr("修饰键移缩 (\(store.modifierMovePreset.shortSymbols) / \(store.modifierResizePreset.shortSymbols))", "Modifier Move/Resize (\(store.modifierMovePreset.shortSymbols))"),
            symbol: "arrow.up.and.down.and.arrow.left.and.right",
            action: #selector(toggleModifierDragAction)
        )
        modDragItem.state = (store.modifierMoveEnabled || store.modifierResizeEnabled) ? .on : .off
        menu.addItem(modDragItem)

        if let frontApp = NSWorkspace.shared.frontmostApplication,
           let bid = frontApp.bundleIdentifier,
           bid != Bundle.main.bundleIdentifier {
            let appName = frontApp.localizedName ?? bid
            let excluded = store.isExcluded(bundleIdentifier: bid)
            let exclTitle = excluded
                ? L10n.tr("恢复对「\(appName)」的分屏", "Re-enable for \"\(appName)\"")
                : L10n.tr("忽略「\(appName)」", "Ignore \"\(appName)\"")
            let exclItem = makeUtilityMenuItem(
                title: exclTitle,
                symbol: excluded ? "checkmark.circle" : "nosign",
                action: #selector(toggleExcludeFrontAppAction(_:))
            )
            exclItem.representedObject = ExcludedAppEntry(bundleIdentifier: bid, displayName: appName)
            menu.addItem(exclItem)
        }

        menu.addItem(.separator())

        // Section 4: App
        menu.addItem(makeUtilityMenuItem(
            title: L10n.tr("偏好设置…", "Settings…"),
            symbol: "gearshape",
            action: #selector(openSettings),
            keyEquivalent: ",",
            modifiers: [.command]
        ))
        menu.addItem(makeUtilityMenuItem(
            title: L10n.tr("检查更新…", "Check for Updates…"),
            symbol: "arrow.triangle.2.circlepath",
            action: #selector(checkUpdatesAction)
        ))
        menu.addItem(makeUtilityMenuItem(
            title: L10n.tr("退出 LumiSnap", "Quit LumiSnap"),
            symbol: "power",
            action: #selector(quitApp),
            keyEquivalent: "q",
            modifiers: [.command]
        ))
    }

    private func setupHotkeys() {
        GlobalHotkeyManager.shared.onActionTriggered = { [weak self] action in
            Task { @MainActor [weak self] in
                self?.executeSnap(action)
            }
        }
        GlobalHotkeyManager.shared.onCustomZoneTriggered = { [weak self] zone in
            Task { @MainActor [weak self] in
                self?.executeCustomZone(zone)
            }
        }
        GlobalHotkeyManager.shared.onWorkspaceTriggered = { workspace in
            Task { @MainActor in
                WorkspaceOrchestrator.shared.applyWorkspace(workspace)
            }
        }
        GlobalHotkeyManager.shared.reloadFromSettings()
    }

    // MARK: - Actions

    public func executeSnap(_ action: SnapAction) {
        let result = AccessibilityWindowManager.shared.performAction(action, promptPermissionIfNeeded: true)
        guard AppSettingsStore.shared.showHUDFeedback else { return }

        switch result {
        case .snapped(let snappedAction, _):
            FloatingHUDToast.show(snappedAction.title, icon: snappedAction.symbolName, duration: 1.0)
        case .snappedCustom(let name, _):
            FloatingHUDToast.show(name, icon: "square.grid.3x2.fill", duration: 1.0)
        case .restored:
            FloatingHUDToast.show(L10n.tr("已还原窗口", "Window Restored"), icon: "arrow.uturn.backward", duration: 1.0)
        case .movedDisplay:
            FloatingHUDToast.show(action.title, icon: action.symbolName, duration: 1.0)
        case .excludedApp(let name):
            FloatingHUDToast.show(
                L10n.tr("「\(name)」已在忽略列表中", "\"\(name)\" is excluded"),
                icon: "nosign",
                tint: .systemOrange,
                duration: 1.5
            )
        case .nothingToRestore:
            FloatingHUDToast.show(L10n.tr("没有可还原的窗口记录", "Nothing to restore"), icon: "info.circle", duration: 1.2)
        case .singleDisplayOnly:
            FloatingHUDToast.show(L10n.tr("当前仅连接了一台显示器", "Only one display connected"), icon: "display", duration: 1.3)
        case .noPermission, .noEligibleWindow:
            break
        }
    }

    public func executeCustomZone(_ zone: CustomZone) {
        let result = AccessibilityWindowManager.shared.performCustomSnap(
            normalizedRect: zone.normalizedRect,
            label: zone.name,
            promptPermissionIfNeeded: true
        )
        guard AppSettingsStore.shared.showHUDFeedback else { return }
        switch result {
        case .snappedCustom(let name, _):
            FloatingHUDToast.show(name, icon: "square.grid.3x2.fill", duration: 1.0)
        case .excludedApp(let name):
            FloatingHUDToast.show(L10n.tr("「\(name)」已在忽略列表中", "\"\(name)\" is excluded"), icon: "nosign", tint: .systemOrange, duration: 1.5)
        default:
            break
        }
    }

    @objc private func triggerSnapFromMenu(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? SnapAction else { return }
        executeSnap(action)
    }

    @objc private func triggerCustomZoneFromMenu(_ sender: NSMenuItem) {
        guard let zone = sender.representedObject as? CustomZone else { return }
        executeCustomZone(zone)
    }

    @objc private func selectActiveCustomLayoutFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        AppSettingsStore.shared.activeCustomLayoutID = id
        if let name = AppSettingsStore.shared.activeCustomLayout?.name, AppSettingsStore.shared.showHUDFeedback {
            FloatingHUDToast.show(L10n.tr("当前拖拽网格：\(name)", "Drag Grid: \(name)"), icon: "square.grid.3x2.fill", duration: 1.4)
        }
    }

    @objc private func triggerWorkspaceFromMenu(_ sender: NSMenuItem) {
        guard let ws = sender.representedObject as? WorkspacePreset else { return }
        WorkspaceOrchestrator.shared.applyWorkspace(ws)
    }

    @objc private func captureDesktopWorkspaceAction() {
        SettingsWindowController.shared.captureCurrentDesktopIntoWorkspace()
    }

    @objc private func requestAccessibilityAction() {
        PermissionManager.ensureAccessibilityPermissionWithAlert()
    }

    @objc private func checkSystemTiling() {
        SystemTiling.current()?.showGuidance()
    }

    @objc private func toggleDragSnapAction() {
        AppSettingsStore.shared.dragSnapEnabled.toggle()
        let on = AppSettingsStore.shared.dragSnapEnabled
        if AppSettingsStore.shared.showHUDFeedback {
            FloatingHUDToast.show(
                on ? L10n.tr("已开启拖拽贴边吸附", "Drag-to-Snap Enabled") : L10n.tr("已暂停拖拽贴边吸附", "Drag-to-Snap Paused"),
                icon: "cursorarrow.motionlines",
                duration: 1.3
            )
        }
    }

    @objc private func toggleModifierDragAction() {
        let store = AppSettingsStore.shared
        let next = !(store.modifierMoveEnabled || store.modifierResizeEnabled)
        store.modifierMoveEnabled = next
        store.modifierResizeEnabled = next
        if store.showHUDFeedback {
            FloatingHUDToast.show(
                next ? L10n.tr("已开启修饰键移缩", "Modifier Move/Resize Enabled") : L10n.tr("已关闭修饰键移缩", "Modifier Move/Resize Disabled"),
                icon: "arrow.up.and.down.and.arrow.left.and.right",
                duration: 1.3
            )
        }
    }

    @objc private func toggleExcludeFrontAppAction(_ sender: NSMenuItem) {
        guard let entry = sender.representedObject as? ExcludedAppEntry else { return }
        let store = AppSettingsStore.shared
        if store.isExcluded(bundleIdentifier: entry.bundleIdentifier) {
            store.removeExcludedApp(bundleIdentifier: entry.bundleIdentifier)
            FloatingHUDToast.show(L10n.tr("已恢复对「\(entry.displayName)」的分屏", "Re-enabled for \"\(entry.displayName)\""), icon: "checkmark.circle", duration: 1.5)
        } else {
            store.addExcludedApp(bundleIdentifier: entry.bundleIdentifier, displayName: entry.displayName)
            FloatingHUDToast.show(L10n.tr("已忽略「\(entry.displayName)」", "Excluded \"\(entry.displayName)\""), icon: "nosign", tint: .systemOrange, duration: 1.5)
        }
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func openCustomLayoutsSettings() {
        SettingsWindowController.shared.show(pane: .customLayouts)
    }

    @objc private func openWorkspacesSettings() {
        SettingsWindowController.shared.show(pane: .workspaces)
    }

    @objc private func checkUpdatesAction() {
        UpdateChecker.shared.checkForUpdates(silentIfLatest: false)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
