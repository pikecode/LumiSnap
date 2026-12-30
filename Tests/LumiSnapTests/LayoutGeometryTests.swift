import XCTest
import CoreGraphics
@testable import LumiSnapCore

final class LayoutGeometryTests: XCTestCase {
    // Mirrors the target dual-4K Retina environment:
    // Screen 0 (primary): (0, 0, 2048, 1152), visible (0, 70, 2048, 1057) -> menu bar 25pt, dock 70pt
    // Screen 1 (left negative-X secondary): (-2048, 0, 2048, 1152), visible (-2048, 0, 2048, 1127) -> menu bar 25pt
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

    func testPrimaryHeightIgnoresArrayOrder() {
        // Put secondary display FIRST in array to ensure we never assume displays.first is primary
        let tallerSecondary = DisplayDescriptor(
            id: 99,
            frame: CGRect(x: -1920, y: 0, width: 1920, height: 1440),
            visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1415)
        )
        let displays = [tallerSecondary, primary]
        XCTAssertEqual(LayoutGeometry.primaryDisplayHeight(from: displays), 1152)
    }

    func testAppKitQuartzRectConversionPrimaryAndNegativeSecondary() {
        let primaryH: CGFloat = 1152

        // Primary visible frame in Quartz should start at y = 25 (menu bar), height = 1057
        let primaryQuartz = LayoutGeometry.visibleQuartzFrame(for: primary, primaryHeight: primaryH)
        XCTAssertEqual(primaryQuartz, CGRect(x: 0, y: 25, width: 2048, height: 1057))
        XCTAssertEqual(LayoutGeometry.quartzRectToAppKit(primaryQuartz, primaryHeight: primaryH), primary.visibleFrame)

        // Left negative-X secondary visible frame in Quartz should keep x = -2048, y = 25, height = 1127
        let leftQuartz = LayoutGeometry.visibleQuartzFrame(for: leftSecondary, primaryHeight: primaryH)
        XCTAssertEqual(leftQuartz, CGRect(x: -2048, y: 25, width: 2048, height: 1127))
        XCTAssertEqual(LayoutGeometry.quartzRectToAppKit(leftQuartz, primaryHeight: primaryH), leftSecondary.visibleFrame)

        // Vertically offset secondary monitor (AppKit y = +200, height = 1080 -> Quartz top = 1152 - 200 - 1080 = -128)
        let offsetRect = CGRect(x: -1920, y: 200, width: 1920, height: 1080)
        let qOffset = LayoutGeometry.appKitRectToQuartz(offsetRect, primaryHeight: primaryH)
        XCTAssertEqual(qOffset, CGRect(x: -1920, y: -128, width: 1920, height: 1080))
        XCTAssertEqual(LayoutGeometry.quartzRectToAppKit(qOffset, primaryHeight: primaryH), offsetRect)
    }

    func testHalvesWithOuterPaddingAndInnerGap() {
        let gaps = GapConfiguration(outerPadding: 12, innerGap: 10, ignoreOuterPaddingWhenMaximized: false)
        let primaryH: CGFloat = 1152

        let left = LayoutGeometry.targetQuartzRect(for: SnapAction.leftHalf.normalizedRect!, in: primary, primaryHeight: primaryH, gaps: gaps)
        let right = LayoutGeometry.targetQuartzRect(for: SnapAction.rightHalf.normalizedRect!, in: primary, primaryHeight: primaryH, gaps: gaps)

        XCTAssertEqual(left.minX, 12)
        XCTAssertEqual(left.minY, 25 + 12)
        XCTAssertEqual(right.maxX, 2048 - 12)
        XCTAssertEqual(right.minX - left.maxX, 10, "Inner gap between halves must equal 10pt")
        XCTAssertEqual(left.width, right.width, accuracy: 1, "Left and right halves should share equal width")
        XCTAssertEqual(left.height, 1057 - 24)
    }

    func testThirdsEqualWidthsAndExactInnerGaps() {
        let gaps = GapConfiguration(outerPadding: 16, innerGap: 12, ignoreOuterPaddingWhenMaximized: false)
        let primaryH: CGFloat = 1152

        let t1 = LayoutGeometry.targetQuartzRect(for: SnapAction.firstThird.normalizedRect!, in: leftSecondary, primaryHeight: primaryH, gaps: gaps)
        let t2 = LayoutGeometry.targetQuartzRect(for: SnapAction.centerThird.normalizedRect!, in: leftSecondary, primaryHeight: primaryH, gaps: gaps)
        let t3 = LayoutGeometry.targetQuartzRect(for: SnapAction.lastThird.normalizedRect!, in: leftSecondary, primaryHeight: primaryH, gaps: gaps)

        XCTAssertEqual(t1.minX, -2048 + 16)
        XCTAssertEqual(t3.maxX, 0 - 16)
        XCTAssertEqual(t2.minX - t1.maxX, 12, accuracy: 1)
        XCTAssertEqual(t3.minX - t2.maxX, 12, accuracy: 1)
        XCTAssertEqual(t1.width, t2.width, accuracy: 1)
        XCTAssertEqual(t2.width, t3.width, accuracy: 1)
    }

    func testFirstTwoThirdsAlignsWithLastThird() {
        let gaps = GapConfiguration(outerPadding: 10, innerGap: 14, ignoreOuterPaddingWhenMaximized: false)
        let primaryH: CGFloat = 1152

        let twoThirds = LayoutGeometry.targetQuartzRect(for: SnapAction.firstTwoThirds.normalizedRect!, in: primary, primaryHeight: primaryH, gaps: gaps)
        let lastThird = LayoutGeometry.targetQuartzRect(for: SnapAction.lastThird.normalizedRect!, in: primary, primaryHeight: primaryH, gaps: gaps)

        XCTAssertEqual(lastThird.minX - twoThirds.maxX, 14, accuracy: 1)
        XCTAssertEqual(twoThirds.minX, 10)
        XCTAssertEqual(lastThird.maxX, 2048 - 10)
    }

    func testMaximizeIgnoreOuterPaddingOption() {
        let primaryH: CGFloat = 1152
        let keepGaps = GapConfiguration(outerPadding: 16, innerGap: 12, ignoreOuterPaddingWhenMaximized: false)
        let ignoreGaps = GapConfiguration(outerPadding: 16, innerGap: 12, ignoreOuterPaddingWhenMaximized: true)

        let withPad = LayoutGeometry.targetQuartzRect(for: .full, in: primary, primaryHeight: primaryH, gaps: keepGaps, isMaximizeAction: true)
        let withoutPad = LayoutGeometry.targetQuartzRect(for: .full, in: primary, primaryHeight: primaryH, gaps: ignoreGaps, isMaximizeAction: true)

        XCTAssertEqual(withPad, CGRect(x: 16, y: 25 + 16, width: 2048 - 32, height: 1057 - 32))
        XCTAssertEqual(withoutPad, CGRect(x: 0, y: 25, width: 2048, height: 1057))
    }

    func testCenterPreservesCurrentSizeAndCycles() {
        let primaryH: CGFloat = 1152
        let current = CGRect(x: 50, y: 80, width: 900, height: 600)

        let c0 = LayoutGeometry.targetQuartzRect(
            for: .center,
            cycleIndex: 0,
            currentWindowQuartzFrame: current,
            in: primary,
            primaryHeight: primaryH,
            gaps: .zero
        )
        XCTAssertEqual(c0?.width, 900)
        XCTAssertEqual(c0?.height, 600)
        XCTAssertEqual(c0?.midX ?? 0, 1024, accuracy: 1)

        let c1 = LayoutGeometry.targetQuartzRect(
            for: .center,
            cycleIndex: 1,
            currentWindowQuartzFrame: current,
            in: primary,
            primaryHeight: primaryH,
            gaps: .zero
        )
        XCTAssertEqual(c1?.width ?? 0, (2048 * 0.70).rounded(), accuracy: 1)
    }

    func testDisplaySpatialOrderingAndAdjacency() {
        let displays = [primary, leftSecondary]
        let ordered = LayoutGeometry.orderedDisplays(displays)
        XCTAssertEqual(ordered.map(\.id), [leftSecondary.id, primary.id])

        XCTAssertEqual(LayoutGeometry.adjacentDisplay(from: leftSecondary, in: displays, step: 1)?.id, primary.id)
        XCTAssertEqual(LayoutGeometry.adjacentDisplay(from: primary, in: displays, step: 1)?.id, leftSecondary.id)
        XCTAssertEqual(LayoutGeometry.adjacentDisplay(from: primary, in: displays, step: -1)?.id, leftSecondary.id)
    }

    func testCrossDisplayProportionalMappingWithNegativeCoordinates() {
        let smallLaptop = DisplayDescriptor(
            id: 3,
            frame: CGRect(x: -1440, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: -1440, y: 0, width: 1440, height: 875)
        )
        let primaryH = primary.frame.height
        // Window occupying right half of primary screen
        let rightHalfOnPrimary = CGRect(x: 1024, y: 25, width: 1024, height: 1057)

        let mapped = LayoutGeometry.crossDisplayTargetQuartzRect(
            windowQuartzFrame: rightHalfOnPrimary,
            from: primary,
            to: smallLaptop,
            primaryHeight: primaryH,
            gaps: .zero
        )

        // Should land on the right half of the negative-X laptop screen
        XCTAssertEqual(mapped.minX, -720, accuracy: 1)
        XCTAssertEqual(mapped.width, 720, accuracy: 1)
        XCTAssertEqual(mapped.height, 875, accuracy: 1)
    }

    func testConstrainedWindowStaysAgainstRequestedSide() throws {
        let screen = DisplayDescriptor(
            id: 1,
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 52, width: 1920, height: 1003)
        )
        let visible = LayoutGeometry.visibleQuartzFrame(for: screen, primaryHeight: 1080)
        for action in [SnapAction.leftHalf, .rightHalf, .bottomRight] {
            let target = try XCTUnwrap(LayoutGeometry.targetQuartzRect(
                for: action, currentWindowQuartzFrame: .zero, in: screen, primaryHeight: 1080, gaps: .zero
            ))
            XCTAssertEqual(target.width, 960)
            XCTAssertEqual(LayoutGeometry.calibratedQuartzOrigin(
                for: action, target: target, actual: target, visibleQuartzFrame: visible
            ), target.origin)

            var actual = target
            actual.size.width = 715
            if action == .bottomRight { actual.size.height = 502 }
            let origin = LayoutGeometry.calibratedQuartzOrigin(
                for: action, target: target, actual: actual, visibleQuartzFrame: visible
            )
            XCTAssertEqual(origin.x, action == .leftHalf ? 0 : 1205)
            XCTAssertEqual(origin.y, action == .bottomRight ? 526 : 25)
        }
    }

    func testRightSnapPreservesPaddingAcrossConstrainedSizesAndCycles() throws {
        let visible = LayoutGeometry.visibleQuartzFrame(for: leftSecondary, primaryHeight: 1152)
        for cycle in 0..<3 {
            let target = try XCTUnwrap(LayoutGeometry.targetQuartzRect(
                for: .rightHalf, cycleIndex: cycle, currentWindowQuartzFrame: .zero,
                in: leftSecondary, primaryHeight: 1152, gaps: GapConfiguration(outerPadding: 12, innerGap: 8)
            ))
            for difference: CGFloat in [-5, -1, 1, 100] {
                var actual = target
                actual.size.width += difference
                let origin = LayoutGeometry.calibratedQuartzOrigin(
                    for: .rightHalf, target: target, actual: actual, visibleQuartzFrame: visible
                )
                XCTAssertEqual(origin.x + actual.width, -12)
                XCTAssertEqual(origin.y, target.minY)
                XCTAssertEqual(LayoutGeometry.calibratedQuartzOrigin(
                    for: nil, target: target, actual: actual, visibleQuartzFrame: visible
                ), LayoutGeometry.clampQuartzOrigin(
                    origin: actual.origin, actualSize: actual.size, visibleQuartzFrame: visible
                ))
            }
        }
    }

    func testClampQuartzOriginPreventsMinSizeOverflow() {
        let visible = CGRect(x: -2048, y: 25, width: 2048, height: 1127)
        // Requested right-third at x = -682, but app forced minWidth = 900 -> overflows x = 0!
        let clamped = LayoutGeometry.clampQuartzOrigin(
            origin: CGPoint(x: -682, y: 900),
            actualSize: CGSize(width: 900, height: 400),
            visibleQuartzFrame: visible
        )
        XCTAssertEqual(clamped.x, -900)
        XCTAssertEqual(clamped.y, 1152 - 400)
    }
}
