import XCTest
import CoreGraphics
@testable import LumiSnapCore

final class Phase2EngineTests: XCTestCase {
    private let primary = DisplayDescriptor(
        id: 1,
        frame: CGRect(x: 0, y: 0, width: 2048, height: 1152),
        visibleFrame: CGRect(x: 0, y: 70, width: 2048, height: 1057)
    )
    private let leftSecondary = DisplayDescriptor(
        id: 2,
        frame: CGRect(x: -2048, y: 0, width: 2048, height: 1152),
        visibleFrame: CGRect(x: -2048, y: 0, width: 2048, height: 1127)
    )
    private var displays: [DisplayDescriptor] { [leftSecondary, primary] }

    // MARK: - Custom Layouts

    func testBuiltInCustomLayoutPresetsAndHitTestingOnNegativeDisplay() {
        let presets = CustomLayoutTemplate.builtInPresets()
        XCTAssertEqual(presets.count, 4)

        // 1:2:1 three-column preset (25% / 50% / 25%)
        let threeCol = presets[2]
        XCTAssertEqual(threeCol.zones.count, 3)

        // Hit center 50% zone on left negative-X display (-2048..0 -> center is x = -1024)
        let centerHit = CustomLayoutHitTester.hitTest(
            cursorQuartz: CGPoint(x: -1024, y: 500),
            displays: displays,
            template: threeCol,
            gaps: GapConfiguration(outerPadding: 10, innerGap: 10)
        )
        XCTAssertNotNil(centerHit)
        XCTAssertEqual(centerHit?.displayID, leftSecondary.id)
        XCTAssertEqual(centerHit?.zone.id, threeCol.zones[1].id)
        XCTAssertEqual(centerHit?.targetQuartzRect.midX ?? 0, -1024, accuracy: 2)

        // Hit right 25% zone on primary display
        let rightHit = CustomLayoutHitTester.hitTest(
            cursorQuartz: CGPoint(x: 1900, y: 400),
            displays: displays,
            template: threeCol,
            gaps: .zero
        )
        XCTAssertEqual(rightHit?.displayID, primary.id)
        XCTAssertEqual(rightHit?.zone.id, threeCol.zones[2].id)
    }

    func testCustomLayoutOverlappingZonesPickSmallestAreaAndSanitize() {
        let big = CustomZone(name: "Full", normalizedRect: .full)
        let nested = CustomZone(name: "Focus", normalizedRect: NormalizedRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        let template = CustomLayoutTemplate(name: "Nested", zones: [big, nested])

        let hit = CustomLayoutHitTester.hitTest(
            cursorQuartz: CGPoint(x: 1024, y: 550),
            displays: displays,
            template: template,
            gaps: .zero
        )
        XCTAssertEqual(hit?.zone.id, nested.id, "Nested smaller zone should take priority over overlapping full zone")

        let sanitized = CustomLayoutHitTester.sanitizedRect(x: 0.95, y: -0.2, width: 0.5, height: 0.01)
        XCTAssertEqual(sanitized.x, 0.9, accuracy: 0.001)
        XCTAssertEqual(sanitized.y, 0.0, accuracy: 0.001)
        XCTAssertEqual(sanitized.width, 0.1, accuracy: 0.001)
        XCTAssertEqual(sanitized.height, 0.1, accuracy: 0.001)
    }

    // MARK: - Modifier Move & Resize

    func testModifierChordExactMatching() {
        let ctrlOpt: CGEventFlags = [.maskControl, .maskAlternate]
        let ctrlOptShift: CGEventFlags = [.maskControl, .maskAlternate, .maskShift]
        let ctrlOptWithCaps: CGEventFlags = [.maskControl, .maskAlternate, .maskAlphaShift]

        XCTAssertTrue(ModifierChordPreset.controlOption.matchesExactly(ctrlOpt))
        XCTAssertTrue(ModifierChordPreset.controlOption.matchesExactly(ctrlOptWithCaps))
        XCTAssertFalse(ModifierChordPreset.controlOption.matchesExactly(ctrlOptShift))
        XCTAssertTrue(ModifierChordPreset.controlOptionShift.matchesExactly(ctrlOptShift))
    }

    func testNineZoneResizeAnchorsAndClamping() {
        let frame = CGRect(x: 100, y: 100, width: 900, height: 600)

        XCTAssertEqual(ModifierDragGeometry.resizeAnchor(forQuartzPoint: CGPoint(x: 150, y: 150), in: frame), .topLeft)
        XCTAssertEqual(ModifierDragGeometry.resizeAnchor(forQuartzPoint: CGPoint(x: 550, y: 150), in: frame), .top)
        XCTAssertEqual(ModifierDragGeometry.resizeAnchor(forQuartzPoint: CGPoint(x: 950, y: 150), in: frame), .topRight)
        XCTAssertEqual(ModifierDragGeometry.resizeAnchor(forQuartzPoint: CGPoint(x: 150, y: 400), in: frame), .left)
        XCTAssertEqual(ModifierDragGeometry.resizeAnchor(forQuartzPoint: CGPoint(x: 550, y: 400), in: frame), .bottomRight) // center defaults to bottomRight
        XCTAssertEqual(ModifierDragGeometry.resizeAnchor(forQuartzPoint: CGPoint(x: 950, y: 400), in: frame), .right)
        XCTAssertEqual(ModifierDragGeometry.resizeAnchor(forQuartzPoint: CGPoint(x: 150, y: 650), in: frame), .bottomLeft)
        XCTAssertEqual(ModifierDragGeometry.resizeAnchor(forQuartzPoint: CGPoint(x: 550, y: 650), in: frame), .bottom)
        XCTAssertEqual(ModifierDragGeometry.resizeAnchor(forQuartzPoint: CGPoint(x: 950, y: 650), in: frame), .bottomRight)

        // Resize top-left inward by huge delta -> must clamp to minSize without inverting
        let clamped = ModifierDragGeometry.resizedFrame(
            initial: frame,
            delta: CGPoint(x: 2000, y: 2000),
            anchor: .topLeft,
            minSize: CGSize(width: 240, height: 160)
        )
        XCTAssertEqual(clamped.width, 240)
        XCTAssertEqual(clamped.height, 160)
        XCTAssertEqual(clamped.maxX, frame.maxX)
        XCTAssertEqual(clamped.maxY, frame.maxY)

        // Move frame across negative coordinates
        let moved = ModifierDragGeometry.movedFrame(initial: frame, delta: CGPoint(x: -500, y: 40))
        XCTAssertEqual(moved, CGRect(x: -400, y: 140, width: 900, height: 600))
    }

    // MARK: - Workspaces

    func testWorkspaceCaptureAndDisplayResolutionWithDisconnectFallback() {
        // Window occupying left half of negative-X secondary display
        let winOnSecondary = CGRect(x: -2048, y: 25, width: 1024, height: 1127)
        let captured = WorkspaceMatcher.capturePlacement(windowQuartzFrame: winOnSecondary, in: displays)
        XCTAssertEqual(captured?.displayTarget, .secondary)
        XCTAssertEqual(captured?.normalizedRect.x ?? -1, 0.0, accuracy: 0.01)
        XCTAssertEqual(captured?.normalizedRect.width ?? -1, 0.5, accuracy: 0.01)
        XCTAssertEqual(captured?.normalizedRect.height ?? -1, 1.0, accuracy: 0.01)

        // When both displays connected, .secondary resolves to leftSecondary
        XCTAssertEqual(WorkspaceMatcher.resolveDisplay(for: .secondary, in: displays)?.id, leftSecondary.id)
        XCTAssertEqual(WorkspaceMatcher.resolveDisplay(for: .primary, in: displays)?.id, primary.id)

        // When secondary monitor is disconnected, .secondary safely falls back to primary
        XCTAssertEqual(WorkspaceMatcher.resolveDisplay(for: .secondary, in: [primary])?.id, primary.id)
    }

    // MARK: - Settings Persistence & Cross-Domain Shortcut Deduplication

    func testPhase2SettingsPersistenceAndCrossDomainShortcutDedup() {
        let suite = "com.pikecode.LumiSnap.phase2.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            XCTFail("Failed to allocate isolated UserDefaults")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = AppSettingsStore(defaults: defaults)
        XCTAssertEqual(store.customLayouts.count, 4)
        XCTAssertTrue(store.modifierMoveEnabled)
        XCTAssertTrue(store.modifierResizeEnabled)
        XCTAssertEqual(store.modifierMovePreset, .controlOption)
        XCTAssertEqual(store.modifierResizePreset, .controlOptionShift)

        // Assign leftHalf's shortcut to a custom zone -> must clear leftHalf automatically!
        let stolenCombo = store.combo(for: .leftHalf)!
        let layout = store.customLayouts[0]
        let zone = layout.zones[0]
        store.setShortcut(stolenCombo, forCustomZoneID: zone.id, inLayoutID: layout.id)
        XCTAssertNil(store.combo(for: .leftHalf))
        XCTAssertEqual(store.customLayouts[0].zones[0].shortcut, stolenCombo)

        // Now assign the same combo to a workspace -> must clear the custom zone!
        let ws = WorkspacePreset(name: "Coding", rules: [
            WorkspaceWindowRule(bundleIdentifier: "com.apple.Terminal", appName: "Terminal", normalizedRect: .full)
        ])
        store.upsertWorkspace(ws)
        store.setShortcut(stolenCombo, forWorkspaceID: ws.id)
        XCTAssertNil(store.customLayouts[0].zones[0].shortcut)
        XCTAssertEqual(store.workspaces.first?.shortcut, stolenCombo)

        // Persist modifier settings and reload
        store.modifierMovePreset = .optionCommand
        store.modifierDragRequiresMouseDown = true
        store.customGridModifier = .shift

        let reloaded = AppSettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.modifierMovePreset, .optionCommand)
        XCTAssertTrue(reloaded.modifierDragRequiresMouseDown)
        XCTAssertEqual(reloaded.customGridModifier, .shift)
        XCTAssertEqual(reloaded.workspaces.count, 1)
        XCTAssertEqual(reloaded.workspaces.first?.shortcut, stolenCombo)
    }
}
