import XCTest
import AppKit
@testable import LumiSnap
@testable import LumiSnapCore

@MainActor
final class LumiSnapAppTests: XCTestCase {
    override func setUp() {
        super.setUp()
        _ = NSApplication.shared
    }

    func testAppDelegateMainMenuAndStatusMenuStructure() {
        let delegate = AppDelegate()
        delegate.setupMainMenu()

        guard let mainMenu = NSApp.mainMenu else {
            XCTFail("Expected implicit NSApp.mainMenu to be installed")
            return
        }
        // App + Edit + Window
        XCTAssertEqual(mainMenu.items.count, 3)
        let editMenu = mainMenu.items[1].submenu
        XCTAssertTrue(editMenu?.items.contains(where: { $0.keyEquivalent == "c" }) ?? false)
        XCTAssertTrue(editMenu?.items.contains(where: { $0.keyEquivalent == "v" }) ?? false)
        let windowMenu = mainMenu.items[2].submenu
        XCTAssertTrue(windowMenu?.items.contains(where: { $0.keyEquivalent == "w" }) ?? false)

        // Status menu uses native right-aligned key equivalents & section headers
        delegate.rebuildMenu()
        let items = delegate.statusMenu.items
        XCTAssertGreaterThan(items.count, 10)
        XCTAssertTrue(items.contains(where: { $0.isSectionHeader }), "Status menu must use native NSMenuItem.sectionHeader")
        let leftItem = items.first(where: { ($0.representedObject as? SnapAction) == .leftHalf })
        XCTAssertNotNil(leftItem)
        XCTAssertFalse(leftItem?.keyEquivalent.isEmpty ?? true, "Snap menu items must bind native keyEquivalent")

        // Verify Phase 2 submenus (Custom Layouts & Workspaces) exist
        let hasCustomSubmenu = items.contains(where: { $0.submenu != nil && ($0.title.contains("自定义布局") || $0.title.contains("Custom Layouts")) })
        let hasWorkspacesSubmenu = items.contains(where: { $0.submenu != nil && ($0.title.contains("工作区") || $0.title.contains("Workspaces")) })
        XCTAssertTrue(hasCustomSubmenu, "Status menu must expose Custom Layouts submenu")
        XCTAssertTrue(hasWorkspacesSubmenu, "Status menu must expose Workspaces submenu")
    }

    func testSettingsWindowAllPanesLayoutInLightAndDark() {
        let controller = SettingsWindowController.shared
        guard let win = controller.window else {
            XCTFail("Settings window should exist")
            return
        }

        let renderDir = ProcessInfo.processInfo.environment["LUMISNAP_RENDER_SNAPSHOTS_DIR"]
        for (modeName, appearanceName) in [("light", NSAppearance.Name.aqua), ("dark", NSAppearance.Name.darkAqua)] {
            win.appearance = NSAppearance(named: appearanceName)
            for pane in SettingsWindowController.Pane.allCases {
                controller.selectPane(pane)
                win.contentView?.layoutSubtreeIfNeeded()
                XCTAssertEqual(controller.selectedPane, pane)
                XCTAssertGreaterThan(win.frame.width, 700)
                XCTAssertGreaterThan(win.frame.height, 500)

                if let renderDir, let contentView = win.contentView {
                    let bounds = contentView.bounds
                    if let rep = contentView.bitmapImageRepForCachingDisplay(in: bounds) {
                        contentView.cacheDisplay(in: bounds, to: rep)
                        if let png = rep.representation(using: .png, properties: [:]) {
                            let url = URL(fileURLWithPath: renderDir)
                                .appendingPathComponent("settings_\(pane.rawValue)_\(modeName).png")
                            try? png.write(to: url)
                        }
                    }
                }
            }
        }
        win.appearance = nil
    }

    func testSnapPreviewOverlayShowAndHideIncludingNegativeDisplay() {
        let overlay = SnapPreviewOverlay.shared
        overlay.show(
            quartzFrame: CGRect(x: -2048, y: 25, width: 1024, height: 1127),
            action: .leftHalf,
            primaryHeight: 1152
        )
        XCTAssertTrue(overlay.isVisible)
        overlay.hide(animated: false)
        XCTAssertFalse(overlay.isVisible)

        // Custom layout grid overlay on negative-X display
        let leftDisplay = DisplayDescriptor(
            id: 2,
            frame: CGRect(x: -2048, y: 0, width: 2048, height: 1152),
            visibleFrame: CGRect(x: -2048, y: 0, width: 2048, height: 1127)
        )
        let template = CustomLayoutTemplate.builtInPresets()[2]
        overlay.showCustomGrid(
            template: template,
            hoveredZoneID: template.zones[1].id,
            on: leftDisplay,
            primaryHeight: 1152,
            gaps: GapConfiguration(outerPadding: 8, innerGap: 8)
        )
        XCTAssertTrue(overlay.isGridVisible)
        overlay.hideAll(animated: false)
        XCTAssertFalse(overlay.isGridVisible)
    }

    func testBuiltInActionSymbolsResolve() {
        for action in SnapAction.allCases {
            XCTAssertNotNil(NSImage(systemSymbolName: action.symbolName, accessibilityDescription: nil), action.rawValue)
        }
    }

    func testSystemTilingDistinguishesMissingSettingsFromEnabledGestures() {
        let partial = SystemTiling(usesOptionGrid: true, preferences: [
            "EnableTilingByEdgeDrag": true, "EnableTopTilingByEdgeDrag": false
        ])
        XCTAssertEqual(partial.enabled, [.sides])
        XCTAssertEqual(partial.unknown, [.option])
        let disabled = SystemTiling(usesOptionGrid: false, preferences: [
            "EnableTilingByEdgeDrag": 0, "EnableTopTilingByEdgeDrag": false,
            "EnableTilingOptionAccelerator": true
        ])
        XCTAssertTrue(disabled.enabled.isEmpty)
        XCTAssertTrue(disabled.unknown.isEmpty)
        let defaults = SystemTiling(usesOptionGrid: true, preferences: [:])
        XCTAssertTrue(defaults.enabled.isEmpty)
        XCTAssertEqual(defaults.unknown, [.sides, .top, .option])
    }
}
