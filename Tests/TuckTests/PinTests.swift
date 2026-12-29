import Cocoa
import XCTest
@testable import Tuck

final class PinTests: XCTestCase {
    /// A model listing one item, which reports every pin or unpin it is asked for.
    private func makeModel(pinned: Bool, onSet: @escaping (Bool) -> Void) -> PanelModel {
        let item = MenuBarItem(element: AXUIElementCreateSystemWide(), app: .current, detail: "Item",
                               frame: CGRect(x: 100, y: 0, width: 30, height: 24))
        let model = PanelModel()
        model.isPinned = { _ in pinned }
        model.onSetPinned = { _, pinned in onSet(pinned) }
        model.items = [item]
        return model
    }

    override func setUp() {
        // The test runner is an Apple app, and pinned system items cannot be unpinned while this is on.
        UserDefaults.standard.set(false, forKey: Settings.keepSystemItemsVisibleKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: Settings.keepSystemItemsVisibleKey)
    }

    func testTogglingPinsAnItemThatIsNotPinned() {
        var requests: [Bool] = []
        makeModel(pinned: false) { requests.append($0) }.togglePinOfSelection()
        XCTAssertEqual(requests, [true])
    }

    func testTogglingUnpinsAPinnedItem() {
        var requests: [Bool] = []
        makeModel(pinned: true) { requests.append($0) }.togglePinOfSelection()
        XCTAssertEqual(requests, [false])
    }

    func testNothingHappensWithoutASelection() {
        var requests: [Bool] = []
        let model = makeModel(pinned: false) { requests.append($0) }
        model.query = "no such item"
        model.togglePinOfSelection()
        XCTAssertEqual(requests, [])
    }
}
