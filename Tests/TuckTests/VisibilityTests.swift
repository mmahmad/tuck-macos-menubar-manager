import XCTest
@testable import Tuck

final class VisibilityTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let rightOfNotch = CGRect(x: 850, y: 950, width: 662, height: 32)

    private func item(at x: CGFloat) -> CGRect {
        CGRect(x: x, y: 0, width: 30, height: 24)
    }

    private func visibility(at x: CGFloat, notch: Bool) -> MenuBarItem.Visibility {
        MenuBarItem.visibility(of: item(at: x), screenFrame: screen, topRightArea: notch ? rightOfNotch : nil)
    }

    func testItemsPushedOffTheLeftEdgeAreHidden() {
        XCTAssertEqual(visibility(at: -9000, notch: true), .hidden)
        XCTAssertEqual(visibility(at: -9000, notch: false), .hidden)
        XCTAssertEqual(visibility(at: -1, notch: false), .hidden)
    }

    func testLeftEdgeItselfIsNotHidden() {
        XCTAssertEqual(visibility(at: 0, notch: false), .visible)
    }

    func testItemsLeftOfTheRightHandAreaAreBehindTheNotch() {
        XCTAssertEqual(visibility(at: 800, notch: true), .notch)
        XCTAssertEqual(visibility(at: 849, notch: true), .notch)
    }

    func testItemsInTheRightHandAreaAreVisible() {
        XCTAssertEqual(visibility(at: 850, notch: true), .visible)
        XCTAssertEqual(visibility(at: 1400, notch: true), .visible)
    }

    func testNothingIsBehindTheNotchOnAScreenWithoutOne() {
        XCTAssertEqual(visibility(at: 800, notch: false), .visible)
    }

    func testHiddenIsRelativeToTheScreenOrigin() {
        let secondary = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        XCTAssertEqual(MenuBarItem.visibility(of: item(at: 1500), screenFrame: secondary, topRightArea: nil), .hidden)
        XCTAssertEqual(MenuBarItem.visibility(of: item(at: 3000), screenFrame: secondary, topRightArea: nil), .visible)

        let leftOfMain = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        XCTAssertEqual(MenuBarItem.visibility(of: item(at: -100), screenFrame: leftOfMain, topRightArea: nil), .visible)
    }

    func testUnknownScreenCountsAsVisible() {
        XCTAssertEqual(MenuBarItem.visibility(of: item(at: -9000), on: nil), .visible)
    }
}
