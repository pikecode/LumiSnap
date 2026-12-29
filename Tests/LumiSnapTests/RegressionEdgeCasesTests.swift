import XCTest
import CoreGraphics
@testable import LumiSnapCore

/// Regression tests covering multi-monitor negative coordinates, shared display seams,
/// vertical stacking, Dock placements, blacklist idempotency, and restart persistence.
final class RegressionEdgeCasesTests: XCTestCase {
    func testTripleDisplaySpatialOrderingAndWrapAround() {
        let left = DisplayDescriptor(
            id: 10,
            frame: CGRect(x: -2048, y: 0, width: 2048, height: 1152),
            visibleFrame: CGRect(x: -2048, y: 0, width: 2048, height: 1127)
        )
        let center = DisplayDescriptor(
            id: 20,
            frame: CGRect(x: 0, y: 0, width: 2048, height: 1152),
            visibleFrame: CGRect(x: 0, y: 70, width: 2048, height: 1057)
        )
        let right = DisplayDescriptor(
            id: 30,
            frame: CGRect(x: 2048, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 2048, y: 0, width: 1920, height: 1055)
        )

        // Deliberately unsorted array
        let displays = [right, left, center]
        let ordered = LayoutGeometry.orderedDisplays(displays)
        XCTAssertEqual(ordered.map(\.id), [10, 20, 30])

        XCTAssertEqual(LayoutGeometry.adjacentDisplay(from: left, in: displays, step: 1)?.id, 20)
        XCTAssertEqual(LayoutGeometry.adjacentDisplay(from: center, in: displays, step: 1)?.id, 30)
        XCTAssertEqual(LayoutGeometry.adjacentDisplay(from: right, in: displays, step: 1)?.id, 10)
        XCTAssertEqual(LayoutGeometry.adjacentDisplay(from: left, in: displays, step: -1)?.id, 30)
    }

    func testVerticalStackedDisplaysCoordinateConversion() {
        let bottomPrimary = DisplayDescriptor(
            id: 1,
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 60, width: 1920, height: 995)
        )
        // Upper monitor in AppKit has y = +1080, height = 1080 -> Quartz y = 1080 - 1080 - 1080 = -1080
        let topSecondary = DisplayDescriptor(
            id: 2,
            frame: CGRect(x: 0, y: 1080, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 1080, width: 1920, height: 1055)
        )
        let displays = [topSecondary, bottomPrimary]
        let primaryH = LayoutGeometry.primaryDisplayHeight(from: displays)
        XCTAssertEqual(primaryH, 1080)

        let topVisibleQ = LayoutGeometry.visibleQuartzFrame(for: topSecondary, primaryHeight: primaryH)
        XCTAssertEqual(topVisibleQ, CGRect(x: 0, y: -1055, width: 1920, height: 1055))
        XCTAssertEqual(LayoutGeometry.quartzRectToAppKit(topVisibleQ, primaryHeight: primaryH), topSecondary.visibleFrame)

        // Detector should hit top-edge maximize on the upper negative-Y monitor
        let detector = SnapZoneDetector()
        let match = detector.detect(cursorQuartz: CGPoint(x: 960, y: -1076), displays: displays)
        XCTAssertEqual(match?.displayID, topSecondary.id)
        XCTAssertEqual(match?.action, .maximize)
    }

    func testSharedDisplaySeamSnapsToRespectiveMonitor() {
        let left = DisplayDescriptor(
            id: 2,
            frame: CGRect(x: -2048, y: 0, width: 2048, height: 1152),
            visibleFrame: CGRect(x: -2048, y: 0, width: 2048, height: 1127)
        )
        let primary = DisplayDescriptor(
            id: 1,
            frame: CGRect(x: 0, y: 0, width: 2048, height: 1152),
            visibleFrame: CGRect(x: 0, y: 70, width: 2048, height: 1057)
        )
        let displays = [left, primary]
        let detector = SnapZoneDetector()

        // Just left of the seam (x = -3) -> Right Half of left monitor
        let leftSideOfSeam = detector.detect(cursorQuartz: CGPoint(x: -3, y: 500), displays: displays)
        XCTAssertEqual(leftSideOfSeam?.displayID, left.id)
        XCTAssertEqual(leftSideOfSeam?.action, .rightHalf)

        // Just right of the seam (x = +3) -> Left Half of primary monitor
        let rightSideOfSeam = detector.detect(cursorQuartz: CGPoint(x: 3, y: 500), displays: displays)
        XCTAssertEqual(rightSideOfSeam?.displayID, primary.id)
        XCTAssertEqual(rightSideOfSeam?.action, .leftHalf)
    }

    func testLeftDockVisibleFrameRespectsDockWidth() {
        // Primary monitor with a 72pt Dock pinned to the LEFT edge
        let dockedLeft = DisplayDescriptor(
            id: 1,
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 72, y: 0, width: 1848, height: 1055)
        )
        let detector = SnapZoneDetector()
        // Cursor touching the inner edge of the Dock (x = 78) should trigger Left Half
        let match = detector.detect(cursorQuartz: CGPoint(x: 78, y: 500), displays: [dockedLeft])
        XCTAssertEqual(match?.action, .leftHalf)

        let target = LayoutGeometry.targetQuartzRect(
            for: SnapAction.leftHalf.normalizedRect!,
            in: dockedLeft,
            primaryHeight: 1080,
            gaps: GapConfiguration(outerPadding: 8, innerGap: 8)
        )
        XCTAssertEqual(target.minX, 72 + 8)
    }

    func testClearedShortcutsAndBlacklistPersistAcrossRestart() {
        let suite = "com.pikecode.LumiSnap.regression.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            XCTFail("Failed to create isolated defaults")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        do {
            let store = AppSettingsStore(defaults: defaults)
            // Clear a shortcut explicitly and ensure it does NOT resurrect as default on restart
            store.setCombo(nil, for: .center)
            // Duplicate adds to blacklist must be idempotent
            store.addExcludedApp(bundleIdentifier: "com.valvesoftware.steam", displayName: "Steam")
            store.addExcludedApp(bundleIdentifier: "COM.VALVESOFTWARE.STEAM", displayName: "Steam Duplicate")
            XCTAssertEqual(store.excludedApps.count, 1)
        }

        // Simulate full app restart with new store instance
        let restarted = AppSettingsStore(defaults: defaults)
        XCTAssertNil(restarted.combo(for: .center), "Explicitly cleared shortcuts must stay cleared after restart")
        XCTAssertNotNil(restarted.combo(for: .leftHalf))
        XCTAssertEqual(restarted.excludedApps.count, 1)
        XCTAssertTrue(restarted.isExcluded(bundleIdentifier: "com.valvesoftware.steam"))
    }
}
