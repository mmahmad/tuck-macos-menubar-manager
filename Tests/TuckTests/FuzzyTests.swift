import XCTest
@testable import Tuck

final class FuzzyTests: XCTestCase {
    private func score(_ query: String, _ text: String) throws -> Int {
        try XCTUnwrap(Fuzzy.score(query, in: text), "\"\(query)\" should match \"\(text)\"")
    }

    func testBlankQueryMatchesEverythingWithZero() {
        XCTAssertEqual(Fuzzy.score("", in: "Dropbox"), 0)
        XCTAssertEqual(Fuzzy.score("  \t", in: "Dropbox"), 0)
        XCTAssertEqual(Fuzzy.score("", in: ""), 0)
    }

    func testMatchesLettersInOrderWithGaps() {
        XCTAssertNotNil(Fuzzy.score("dbx", in: "Dropbox"))
    }

    func testRejectsMissingOutOfOrderOrTooManyLetters() {
        XCTAssertNil(Fuzzy.score("dz", in: "Dropbox"))
        XCTAssertNil(Fuzzy.score("xd", in: "Dropbox"))
        XCTAssertNil(Fuzzy.score("dropboxx", in: "Dropbox"))
        XCTAssertNil(Fuzzy.score("a", in: ""))
    }

    func testIgnoresCaseAndWhitespaceInQuery() throws {
        let expected = try score("onepass", "OnePassword")
        XCTAssertEqual(try score("ONE Pass", "OnePassword"), expected)
    }

    func testConsecutiveLettersBeatScatteredOnes() throws {
        XCTAssertGreaterThan(try score("dro", "Dropbox"), try score("dpx", "Dropbox"))
    }

    func testWordStartsBeatMidWordLetters() throws {
        XCTAssertGreaterThan(try score("gd", "Google Drive"), try score("gd", "Gadget"))
        XCTAssertGreaterThan(try score("d", "a-d"), try score("d", "aad"))
        // A digit continues a word, so the letter after it is not a word start.
        XCTAssertGreaterThan(try score("d", "1-d"), try score("d", "11d"))
    }

    func testEarlierFirstMatchScoresHigherUpToACap() throws {
        XCTAssertGreaterThan(try score("x", "axaa"), try score("x", "aaax"))
        let atTen = String(repeating: "a", count: 10) + "x"
        let atThirty = String(repeating: "a", count: 30) + "x"
        XCTAssertEqual(try score("x", atTen), try score("x", atThirty))
    }
}
