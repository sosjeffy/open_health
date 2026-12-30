import XCTest
@testable import OuraApp

final class AdaptiveNavigationTests: XCTestCase {
    func testFoldedPhoneKeepsOneDestinationOnScreen() {
        XCTAssertNil(AdaptiveNavigationLayout.panes(
            size: CGSize(width: 466, height: 678), folds: [], accessibility: false))
    }

    func testUnfoldedPhoneUsesOverviewAndReportWithinAvailableWidth() throws {
        let panes = try XCTUnwrap(AdaptiveNavigationLayout.panes(
            size: CGSize(width: 951, height: 669), folds: [], accessibility: false))
        XCTAssertEqual(panes.overview, 390.28, accuracy: 0.001)
        XCTAssertEqual(panes.report, 496.72, accuracy: 0.001)
        XCTAssertEqual(panes.gap, 24)
        XCTAssertEqual(panes.overview + panes.gap + panes.report + 40, 951)
    }

    func testSplitStartsOnlyWhenBothPanesAreUsable() throws {
        XCTAssertNil(AdaptiveNavigationLayout.panes(
            size: CGSize(width: 763, height: 852), folds: [], accessibility: false))
        let panes = try XCTUnwrap(AdaptiveNavigationLayout.panes(
            size: CGSize(width: 764, height: 852), folds: [], accessibility: false))
        XCTAssertEqual(panes.overview, 320)
        XCTAssertEqual(panes.report, 380)
    }

    func testLargeWindowKeepsOverviewReadable() throws {
        let panes = try XCTUnwrap(AdaptiveNavigationLayout.panes(
            size: CGSize(width: 1400, height: 900), folds: [], accessibility: false))
        XCTAssertEqual(panes.overview, 440)
        XCTAssertEqual(panes.report, 896)
    }

    func testVerticalFoldKeepsBothPanesAndTheirMarginsOffCrease() throws {
        let fold = CGRect(x: 490, y: 0, width: 20, height: 900)
        let panes = try XCTUnwrap(AdaptiveNavigationLayout.panes(
            size: CGSize(width: 1000, height: 900), folds: [fold], accessibility: false))
        XCTAssertEqual(panes.overview, 446)
        XCTAssertEqual(panes.report, 446)
        XCTAssertEqual(panes.gap, 68)
        XCTAssertEqual(20 + panes.overview, fold.minX - 24)
        XCTAssertEqual(20 + panes.overview + panes.gap, fold.maxX + 24)
    }

    func testVerticalFoldRequiresUsableWidthOnEachSide() {
        for fold in [CGRect(x: 330, y: 0, width: 20, height: 900),
                     CGRect(x: 650, y: 0, width: 20, height: 900)] {
            XCTAssertNil(AdaptiveNavigationLayout.panes(
                size: CGSize(width: 1000, height: 900), folds: [fold], accessibility: false))
        }
    }

    func testOverlappingVerticalFoldsReserveTheirCombinedRegion() throws {
        let folds = [CGRect(x: 480, y: 0, width: 20, height: 900),
                     CGRect(x: 490, y: 0, width: 30, height: 900)]
        let panes = try XCTUnwrap(AdaptiveNavigationLayout.panes(
            size: CGSize(width: 1000, height: 900), folds: folds, accessibility: false))
        XCTAssertEqual(panes.overview, 436)
        XCTAssertEqual(panes.report, 436)
        XCTAssertEqual(panes.gap, 88)
    }

    func testHorizontalAndOutsideFoldsDoNotChangeSideBySideSizing() {
        let size = CGSize(width: 1000, height: 900)
        let expected = AdaptiveNavigationLayout.panes(size: size, folds: [], accessibility: false)
        let folds = [CGRect(x: 0, y: 440, width: 1000, height: 20),
                     CGRect(x: 1100, y: 0, width: 20, height: 900)]
        XCTAssertEqual(AdaptiveNavigationLayout.panes(
            size: size, folds: folds, accessibility: false), expected)
    }

    func testAccessibilityTextUsesOnePaneEvenInAWideWindow() {
        let size = CGSize(width: 1400, height: 900)
        XCTAssertNil(AdaptiveNavigationLayout.panes(size: size, folds: [], accessibility: true))
        XCTAssertNil(AdaptiveNavigationLayout.panes(
            size: size, folds: [CGRect(x: 690, y: 0, width: 20, height: 900)], accessibility: true))
    }
}
