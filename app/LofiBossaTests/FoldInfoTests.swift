import XCTest
@testable import LofiBossa

/// How the iPhone Duo's hinge and fold pick a layout. The numbers are the Simulator's.
final class FoldInfoTests: XCTestCase {
    private let bookFold = CGRect(x: 455.5, y: 0, width: 40, height: 669)
    private let laptopFold = CGRect(x: 0, y: 455.5, width: 669, height: 40)

    func testClosedOrWithoutAFoldThereIsNothing() {
        XCTAssertNil(FoldInfo(hinge: .closed, divisions: [bookFold]))
        XCTAssertNil(FoldInfo(hinge: .fullyOpen, divisions: []))
        XCTAssertNil(FoldInfo(hinge: nil, divisions: []))
    }

    func testTheFoldsShapeGivesItsDirection() {
        XCTAssertEqual(FoldInfo(hinge: .partiallyOpen, divisions: [bookFold]),
                       FoldInfo(axis: .vertical, isHalfFolded: true, frame: bookFold))
        XCTAssertEqual(FoldInfo(hinge: .partiallyOpen, divisions: [laptopFold]),
                       FoldInfo(axis: .horizontal, isHalfFolded: true, frame: laptopFold))
    }

    func testFlatKeepsTheFoldButIsNotHalfFolded() {
        XCTAssertEqual(FoldInfo(hinge: .fullyOpen, divisions: [bookFold])?.isHalfFolded, false)
        for hinge in [FoldInfo.HingeStatus.fullyOpen, .partiallyOpen] {
            XCTAssertEqual(FoldInfo(hinge: hinge, divisions: [bookFold])?.layout, .twoPage)
            XCTAssertEqual(FoldInfo(hinge: hinge, divisions: [laptopFold])?.layout, .tabletop)
        }
    }

    func testOnlyAFoldThroughTheMiddleDividesTheWindow() {
        XCTAssertTrue(FoldInfo.crosses(bookFold, CGSize(width: 951, height: 669)))
        XCTAssertTrue(FoldInfo.crosses(laptopFold, CGSize(width: 669, height: 951)))
        // One half of Split View: the fold runs along the window's edge.
        XCTAssertFalse(FoldInfo.crosses(CGRect(x: 455.5, y: 0, width: 20, height: 669), CGSize(width: 475.5, height: 669)))
        XCTAssertFalse(FoldInfo.crosses(CGRect(x: -20, y: 0, width: 40, height: 669), CGSize(width: 475.5, height: 669)))
    }
}
