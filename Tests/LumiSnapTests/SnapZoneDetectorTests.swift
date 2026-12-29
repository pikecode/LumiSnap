import XCTest
import CoreGraphics
@testable import LumiSnapCore

final class SnapZoneDetectorTests: XCTestCase {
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

    func testPrimaryEdgesAndCorners() {
        let detector = SnapZoneDetector(bottomEdgeMode: .bottomHalf)

        // Top center -> Maximize
        XCTAssertEqual(detector.detect(cursorQuartz: CGPoint(x: 1024, y: 4), displays: displays)?.action, .maximize)
        // Left middle -> Left Half
        XCTAssertEqual(detector.detect(cursorQuartz: CGPoint(x: 4, y: 500), displays: displays)?.action, .leftHalf)
        // Right middle -> Right Half
        XCTAssertEqual(detector.detect(cursorQuartz: CGPoint(x: 2044, y: 500), displays: displays)?.action, .rightHalf)
        // Bottom middle (bottomHalf mode) -> Bottom Half
        XCTAssertEqual(detector.detect(cursorQuartz: CGPoint(x: 1024, y: 1078), displays: displays)?.action, .bottomHalf)

        // Four corners
        XCTAssertEqual(detector.detect(cursorQuartz: CGPoint(x: 6, y: 12), displays: displays)?.action, .topLeft)
        XCTAssertEqual(detector.detect(cursorQuartz: CGPoint(x: 2040, y: 12), displays: displays)?.action, .topRight)
        XCTAssertEqual(detector.detect(cursorQuartz: CGPoint(x: 6, y: 1076), displays: displays)?.action, .bottomLeft)
        XCTAssertEqual(detector.detect(cursorQuartz: CGPoint(x: 2040, y: 1076), displays: displays)?.action, .bottomRight)

        // Center of screen -> nil
        XCTAssertNil(detector.detect(cursorQuartz: CGPoint(x: 1024, y: 550), displays: displays))
    }

    func testBottomEdgeThirdsMode() {
        let detector = SnapZoneDetector(bottomEdgeMode: .thirds)
        // Primary visible bottom is y = 25 + 1057 = 1082
        XCTAssertEqual(detector.detect(cursorQuartz: CGPoint(x: 400, y: 1078), displays: displays)?.action, .firstThird)
        XCTAssertEqual(detector.detect(cursorQuartz: CGPoint(x: 1024, y: 1078), displays: displays)?.action, .centerThird)
        XCTAssertEqual(detector.detect(cursorQuartz: CGPoint(x: 1700, y: 1078), displays: displays)?.action, .lastThird)
    }

    func testNegativeCoordinateSecondaryDisplaySnapping() {
        let detector = SnapZoneDetector(bottomEdgeMode: .thirds)

        // Far-left edge of left secondary monitor (-2048)
        let leftMatch = detector.detect(cursorQuartz: CGPoint(x: -2044, y: 550), displays: displays)
        XCTAssertEqual(leftMatch?.displayID, leftSecondary.id)
        XCTAssertEqual(leftMatch?.action, .leftHalf)

        // Inner-right seam of left secondary monitor (-4)
        let rightMatch = detector.detect(cursorQuartz: CGPoint(x: -4, y: 550), displays: displays)
        XCTAssertEqual(rightMatch?.displayID, leftSecondary.id)
        XCTAssertEqual(rightMatch?.action, .rightHalf)

        // Top edge of left secondary monitor
        let topMatch = detector.detect(cursorQuartz: CGPoint(x: -1024, y: 6), displays: displays)
        XCTAssertEqual(topMatch?.displayID, leftSecondary.id)
        XCTAssertEqual(topMatch?.action, .maximize)

        // Top-left corner of left secondary monitor
        let tlMatch = detector.detect(cursorQuartz: CGPoint(x: -2042, y: 10), displays: displays)
        XCTAssertEqual(tlMatch?.displayID, leftSecondary.id)
        XCTAssertEqual(tlMatch?.action, .topLeft)
    }

    func testHysteresisPreventsBoundaryFlicker() {
        let detector = SnapZoneDetector(enterEdgeThreshold: 14, exitEdgeThreshold: 28)

        // Enter left edge at x = 10 (< 14)
        let entered = detector.detect(cursorQuartz: CGPoint(x: 10, y: 500), displays: displays, currentMatch: nil)
        XCTAssertEqual(entered?.action, .leftHalf)

        // Without currentMatch, x = 22 would not trigger
        XCTAssertNil(detector.detect(cursorQuartz: CGPoint(x: 22, y: 500), displays: displays, currentMatch: nil))

        // With currentMatch, x = 22 (< 28) sustains .leftHalf smoothly
        let sustained = detector.detect(cursorQuartz: CGPoint(x: 22, y: 500), displays: displays, currentMatch: entered)
        XCTAssertEqual(sustained?.action, .leftHalf)

        // Moving past exit threshold (x = 35 > 28) clears the match
        XCTAssertNil(detector.detect(cursorQuartz: CGPoint(x: 35, y: 500), displays: displays, currentMatch: entered))
    }
}
