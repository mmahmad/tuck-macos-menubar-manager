import XCTest
@testable import Tuck

final class HomeOrderTests: XCTestCase {
    /// A stand-in for the hidden section: open items, return them, and see what order they end up in.
    private struct Bar {
        var hidden: [String]
        var away: [HomeOrder.Away<String>] = []

        init(_ items: String...) { hidden = items }

        mutating func open(_ item: String) {
            away.append(.init(item: item, order: HomeOrder.complete(present: hidden, away: away, same: ==)))
            hidden.removeAll { $0 == item }
        }

        mutating func giveBack(_ item: String) {
            guard let index = away.firstIndex(where: { $0.item == item }) else { return }
            let home = away.remove(at: index)
            let present = hidden
            switch HomeOrder.spot(for: item, in: home.order, same: ==, isPresent: { present.contains($0) }) {
            case .leftOf(let neighbour): hidden.insert(item, at: present.firstIndex(of: neighbour)!)
            case .rightOf(let neighbour): hidden.insert(item, at: present.firstIndex(of: neighbour)! + 1)
            case .separator: hidden.append(item)
            }
        }

        mutating func quit(_ item: String) { hidden.removeAll { $0 == item } }
    }

    func testEachItemReturnsToItsOwnPlace() {
        for item in ["A", "B", "C", "D"] {
            var bar = Bar("A", "B", "C", "D")
            bar.open(item)
            bar.giveBack(item)
            XCTAssertEqual(bar.hidden, ["A", "B", "C", "D"], "after returning \(item)")
        }
    }

    func testNeighboursOutTogetherReturnInEitherOrder() {
        for opened in [["B", "C"], ["C", "B"]] {
            for returned in [["B", "C"], ["C", "B"]] {
                var bar = Bar("A", "B", "C", "D")
                opened.forEach { bar.open($0) }
                returned.forEach { bar.giveBack($0) }
                XCTAssertEqual(bar.hidden, ["A", "B", "C", "D"], "opened \(opened), returned \(returned)")
            }
        }
    }

    func testEverythingOutAtOnce() {
        var bar = Bar("A", "B", "C")
        ["B", "A", "C"].forEach { bar.open($0) }
        ["C", "A", "B"].forEach { bar.giveBack($0) }
        XCTAssertEqual(bar.hidden, ["A", "B", "C"])
    }

    func testSkipsNeighboursThatQuit() {
        var bar = Bar("A", "B", "C", "D")
        bar.open("B")
        bar.quit("C")
        bar.giveBack("B")
        XCTAssertEqual(bar.hidden, ["A", "B", "D"])
    }

    func testFallsBackToTheSeparator() {
        var bar = Bar("A", "B", "C")
        bar.open("A")
        bar.quit("B")
        bar.quit("C")
        bar.hidden = ["New"]
        bar.giveBack("A")
        XCTAssertEqual(bar.hidden, ["New", "A"])
    }

    func testItemWithoutAKnownPlaceGoesToTheSeparator() {
        guard case .separator = HomeOrder.spot(for: "X", in: ["A", "B"], same: ==, isPresent: { _ in true }) else {
            return XCTFail("expected the separator")
        }
    }
}
