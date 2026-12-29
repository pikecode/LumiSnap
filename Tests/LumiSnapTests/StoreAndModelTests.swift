import XCTest
import CoreGraphics
@testable import LumiSnapCore

final class StoreAndModelTests: XCTestCase {
    func testSnapActionDefaultsAreUniqueAndValid() {
        let hotKeyIDs = SnapAction.allCases.map(\.hotKeyID)
        XCTAssertEqual(Set(hotKeyIDs).count, SnapAction.allCases.count, "Every SnapAction must have a unique hotKeyID")

        let combos = SnapAction.allCases.map(\.defaultCombo)
        XCTAssertEqual(Set(combos).count, SnapAction.allCases.count, "Default shortcuts must not conflict with each other")

        for action in SnapAction.allCases {
            XCTAssertFalse(action.defaultCombo.displayString.isEmpty)
            XCTAssertFalse(action.defaultCombo.menuKeyEquivalent.isEmpty)
            XCTAssertFalse(action.symbolName.isEmpty)
        }
    }

    func testWindowHistoryPreservesOriginalAcrossConsecutiveSnapsAndCycles() {
        let store = WindowHistoryStore(maxEntries: 3, cycleWindowSeconds: 4.0)
        let key = WindowKey(pid: 1234, windowNumber: 42)
        let original = CGRect(x: 300, y: 200, width: 800, height: 600)
        let leftHalf = CGRect(x: 0, y: 25, width: 1024, height: 1057)
        let leftTwoThirds = CGRect(x: 0, y: 25, width: 1365, height: 1057)

        // First snap: Left Half (cycle 0)
        store.recordPreSnapIfNeeded(for: key, currentQuartzFrame: original, now: 100)
        XCTAssertEqual(store.nextCycleIndex(for: key, action: .leftHalf, currentQuartzFrame: original, cyclingEnabled: true, now: 100), 0)
        store.recordPostSnap(for: key, action: .leftHalf, cycleIndex: 0, snappedQuartzFrame: leftHalf, now: 100)

        // Second press of Left Half within 1s -> cycle 1 (2/3), original must STILL be `original`
        store.recordPreSnapIfNeeded(for: key, currentQuartzFrame: leftHalf, now: 101)
        XCTAssertEqual(store.nextCycleIndex(for: key, action: .leftHalf, currentQuartzFrame: leftHalf, cyclingEnabled: true, now: 101), 1)
        store.recordPostSnap(for: key, action: .leftHalf, cycleIndex: 1, snappedQuartzFrame: leftTwoThirds, now: 101)

        // Third press -> cycle 2 (1/3)
        XCTAssertEqual(store.nextCycleIndex(for: key, action: .leftHalf, currentQuartzFrame: leftTwoThirds, cyclingEnabled: true, now: 102), 2)

        // Timeout > 4s resets cycle to 0
        XCTAssertEqual(store.nextCycleIndex(for: key, action: .leftHalf, currentQuartzFrame: leftTwoThirds, cyclingEnabled: true, now: 110), 0)

        // Undo Snap restores the very first original frame
        XCTAssertEqual(store.popOriginalFrame(for: key), original)
        XCTAssertNil(store.popOriginalFrame(for: key))
    }

    func testWindowHistoryLRUEviction() {
        let store = WindowHistoryStore(maxEntries: 2)
        let k1 = WindowKey(pid: 1, windowNumber: 1)
        let k2 = WindowKey(pid: 1, windowNumber: 2)
        let k3 = WindowKey(pid: 1, windowNumber: 3)

        store.recordPreSnapIfNeeded(for: k1, currentQuartzFrame: CGRect(x: 0, y: 0, width: 100, height: 100), now: 1)
        store.recordPreSnapIfNeeded(for: k2, currentQuartzFrame: CGRect(x: 0, y: 0, width: 200, height: 200), now: 2)
        store.recordPreSnapIfNeeded(for: k3, currentQuartzFrame: CGRect(x: 0, y: 0, width: 300, height: 300), now: 3)

        XCTAssertEqual(store.count, 2)
        XCTAssertNil(store.peekOriginalFrame(for: k1))
        XCTAssertNotNil(store.peekOriginalFrame(for: k2))
        XCTAssertNotNil(store.peekOriginalFrame(for: k3))
    }

    func testAppSettingsStorePersistenceAndConflicts() {
        let suite = "com.pikecode.LumiSnap.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            XCTFail("Could not create isolated UserDefaults")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = AppSettingsStore(defaults: defaults)
        XCTAssertEqual(store.outerPadding, 0)
        XCTAssertEqual(store.innerGap, 0)
        XCTAssertTrue(store.dragSnapEnabled)

        // Gap clamping & persistence
        store.outerPadding = 100
        XCTAssertEqual(store.outerPadding, 24)
        store.innerGap = 12
        store.ignoreOuterPaddingWhenMaximized = true
        store.bottomEdgeMode = .bottomHalf

        // Conflict resolution: assigning leftHalf's combo to rightHalf clears leftHalf
        let leftCombo = store.combo(for: .leftHalf)!
        store.setCombo(leftCombo, for: .rightHalf)
        XCTAssertEqual(store.combo(for: .rightHalf), leftCombo)
        XCTAssertNil(store.combo(for: .leftHalf))

        // Excluded apps case-insensitive matching
        store.addExcludedApp(bundleIdentifier: "com.apple.Preview", displayName: "Preview")
        XCTAssertTrue(store.isExcluded(bundleIdentifier: "com.apple.preview"))

        // Reload from same UserDefaults
        let reloaded = AppSettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.outerPadding, 24)
        XCTAssertEqual(reloaded.innerGap, 12)
        XCTAssertTrue(reloaded.ignoreOuterPaddingWhenMaximized)
        XCTAssertEqual(reloaded.bottomEdgeMode, .bottomHalf)
        XCTAssertEqual(reloaded.combo(for: .rightHalf), leftCombo)
        XCTAssertNil(reloaded.combo(for: .leftHalf))
        XCTAssertTrue(reloaded.isExcluded(bundleIdentifier: "com.apple.Preview"))

        reloaded.removeExcludedApp(bundleIdentifier: "com.apple.preview")
        XCTAssertFalse(reloaded.isExcluded(bundleIdentifier: "com.apple.Preview"))
    }

    func testSemanticVersionAndTrustedURLs() {
        XCTAssertTrue(SemanticVersionComparator.isNewer(remote: "v1.1.0", than: "1.0.0"))
        XCTAssertFalse(SemanticVersionComparator.isNewer(remote: "1.0.0", than: "1.0.0"))
        XCTAssertFalse(SemanticVersionComparator.isNewer(remote: "0.9.9", than: "1.0.0"))

        XCTAssertTrue(SemanticVersionComparator.isTrustedReleaseURL(URL(string: "https://github.com/pikecode/LumiSnap/releases")!))
        XCTAssertFalse(SemanticVersionComparator.isTrustedReleaseURL(URL(string: "http://github.com/pikecode/LumiSnap")!))
        XCTAssertFalse(SemanticVersionComparator.isTrustedReleaseURL(URL(string: "https://evil.example.com/LumiSnap.dmg")!))
    }
}
