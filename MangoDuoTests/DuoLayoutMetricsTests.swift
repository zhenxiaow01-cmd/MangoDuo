import CoreGraphics
import XCTest
@testable import MangoDuo

final class DuoLayoutMetricsTests: XCTestCase {
    func testOuterCompactPosture() {
        let layout = DuoLayoutMetrics.resolve(
            containerSize: CGSize(width: 393, height: 852),
            divisionRects: [],
            occlusionRects: [CGRect(x: 130, y: 11, width: 126, height: 37)],
            isPartiallyOpen: false,
            isCompactWidth: true
        )

        XCTAssertEqual(layout.posture, .outerCompact)
        XCTAssertEqual(layout.recommendedGridColumns, 2)
        XCTAssertNil(layout.creaseRect)
        XCTAssertEqual(layout.topOcclusionInset, 48, accuracy: 0.1)
        XCTAssertFalse(layout.primaryFrame.intersects(layout.secondaryFrame))
    }

    func testUnfoldedInnerLandscapeSplit() {
        // iPhone Duo unfolded inner display: 890x626 pt
        let layout = DuoLayoutMetrics.resolve(
            containerSize: CGSize(width: 890, height: 626),
            divisionRects: [],
            occlusionRects: [],
            isPartiallyOpen: false,
            isCompactWidth: false
        )

        XCTAssertEqual(layout.posture, .innerLandscapeSplit)
        XCTAssertEqual(layout.recommendedGridColumns, 5)
        XCTAssertEqual(layout.primaryFrame.width + layout.secondaryFrame.width, 890, accuracy: 0.5)
        XCTAssertFalse(layout.primaryFrame.intersects(layout.secondaryFrame))
    }

    func testUnfoldedInnerPortrait() {
        let layout = DuoLayoutMetrics.resolve(
            containerSize: CGSize(width: 626, height: 890),
            divisionRects: [],
            occlusionRects: [],
            isPartiallyOpen: false,
            isCompactWidth: false
        )

        XCTAssertEqual(layout.posture, .innerPortrait)
        XCTAssertEqual(layout.recommendedGridColumns, 3)
        XCTAssertGreaterThan(layout.primaryFrame.height, 300)
        XCTAssertFalse(layout.primaryFrame.intersects(layout.secondaryFrame))
    }

    func testHalfFoldTabletopAvoidsHorizontalCreaseCompletely() {
        let crease = CGRect(x: 0, y: 305, width: 890, height: 16)
        let layout = DuoLayoutMetrics.resolve(
            containerSize: CGSize(width: 890, height: 626),
            divisionRects: [crease],
            occlusionRects: [],
            isPartiallyOpen: true,
            isCompactWidth: false
        )

        guard case .halfFoldTabletop(let creaseY, let creaseHeight) = layout.posture else {
            return XCTFail("Expected halfFoldTabletop posture, got \(layout.posture)")
        }
        XCTAssertEqual(creaseY, 305, accuracy: 0.5)
        XCTAssertEqual(creaseHeight, 16, accuracy: 0.5)
        XCTAssertNotNil(layout.creaseRect)
        // Primary (video) must sit strictly above crease; secondary (deck) strictly below crease.
        XCTAssertLessThanOrEqual(layout.primaryFrame.maxY, creaseY + 0.01)
        XCTAssertGreaterThanOrEqual(layout.secondaryFrame.minY, creaseY + creaseHeight - 0.01)
        XCTAssertFalse(layout.primaryFrame.intersects(layout.creaseRect!))
        XCTAssertFalse(layout.secondaryFrame.intersects(layout.creaseRect!))
    }

    func testHalfFoldBookAvoidsVerticalCreaseCompletely() {
        let crease = CGRect(x: 306, y: 0, width: 14, height: 890)
        let layout = DuoLayoutMetrics.resolve(
            containerSize: CGSize(width: 626, height: 890),
            divisionRects: [crease],
            occlusionRects: [],
            isPartiallyOpen: true,
            isCompactWidth: false
        )

        guard case .halfFoldBook(let creaseX, let creaseWidth) = layout.posture else {
            return XCTFail("Expected halfFoldBook posture, got \(layout.posture)")
        }
        XCTAssertEqual(creaseX, 306, accuracy: 0.5)
        XCTAssertEqual(creaseWidth, 14, accuracy: 0.5)
        XCTAssertLessThanOrEqual(layout.primaryFrame.maxX, creaseX + 0.01)
        XCTAssertGreaterThanOrEqual(layout.secondaryFrame.minX, creaseX + creaseWidth - 0.01)
    }
}
