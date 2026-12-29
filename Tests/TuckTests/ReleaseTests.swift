import XCTest
@testable import Tuck

final class ReleaseTests: XCTestCase {
    private func json(tag: String = "v0.3.0", asset: String = "Tuck-0.3.0.zip", scheme: String = "https") -> Data {
        Data("""
        {"tag_name": "\(tag)", "html_url": "https://github.com/o/r/releases/tag/\(tag)", "draft": false,
         "assets": [{"name": "notes.txt", "browser_download_url": "https://github.com/notes.txt"},
                    {"name": "\(asset)", "browser_download_url": "\(scheme)://github.com/\(asset)"}]}
        """.utf8)
    }

    func testVersionsCompareByNumberNotByText() throws {
        XCTAssertLessThan(try XCTUnwrap(AppVersion("0.9.0")), try XCTUnwrap(AppVersion("0.10.0")))
        XCTAssertLessThan(try XCTUnwrap(AppVersion("0.9.9")), try XCTUnwrap(AppVersion("1.0")))
        XCTAssertLessThan(try XCTUnwrap(AppVersion("1.0")), try XCTUnwrap(AppVersion("1.0.1")))
        XCTAssertEqual(AppVersion("v1.0"), AppVersion("1.0.0"))
    }

    func testAnythingButNumbersIsNotAVersion() {
        for text in ["", "v", "1..2", "1.0-beta", "latest", "-1.0", "1.0.", "99999999999999999999"] {
            XCTAssertNil(AppVersion(text), text)
        }
    }

    func testReadsTheVersionAndDownload() throws {
        let release = try XCTUnwrap(Release(json: json()))
        XCTAssertEqual(release.version.description, "0.3.0")
        XCTAssertEqual(release.zip.absoluteString, "https://github.com/Tuck-0.3.0.zip")
        XCTAssertEqual(release.page.absoluteString, "https://github.com/o/r/releases/tag/v0.3.0")
    }

    func testIgnoresReleasesItCannotInstall() {
        XCTAssertNil(Release(json: json(asset: "Tuck-0.2.0.zip")))
        XCTAssertNil(Release(json: json(tag: "nightly")))
        XCTAssertNil(Release(json: json(scheme: "http")))
        XCTAssertNil(Release(json: Data("{}".utf8)))
    }

    // MARK: - Rolling back

    private func list(_ versions: String..., prerelease: Bool = false) throws -> [Release] {
        let entries = versions.map { version in
            """
            {"tag_name": "v\(version)", "html_url": "https://github.com/r", "draft": false, "prerelease": \(prerelease),
             "assets": [{"name": "Tuck-\(version).zip", "browser_download_url": "https://github.com/z"}]}
            """
        }
        return try XCTUnwrap(Release.list(json: Data("[\(entries.joined(separator: ","))]".utf8)))
    }

    private func previous(to version: String, in releases: [Release]) throws -> String? {
        Release.previous(to: try XCTUnwrap(AppVersion(version)), in: releases)?.version.description
    }

    func testRollsBackToTheNewestOlderRelease() throws {
        let releases = try list("0.9.0", "0.11.0", "0.10.0", "0.4.0")
        XCTAssertEqual(try previous(to: "0.11.0", in: releases), "0.10.0")
        XCTAssertEqual(try previous(to: "0.10.0", in: releases), "0.9.0")
        XCTAssertNil(try previous(to: "0.4.0", in: releases))
    }

    func testRollsBackFromAReleaseThatWasWithdrawn() throws {
        XCTAssertEqual(try previous(to: "0.5.0", in: list("0.4.0", "0.3.1")), "0.4.0")
    }

    func testNeverRollsBackToAVersionWithoutTheReleaseKey() throws {
        let releases = try list("0.3.0", "0.2.0", "0.1.0")
        XCTAssertEqual(try previous(to: "0.3.1", in: releases), "0.3.0")
        XCTAssertNil(try previous(to: "0.3.0", in: releases))
    }

    func testListLeavesOutPrereleasesAndTellsFailureFromNothing() throws {
        XCTAssertEqual(try list("0.4.0", prerelease: true), [])
        XCTAssertEqual(Release.list(json: Data("[]".utf8)), [])
        XCTAssertNil(Release.list(json: Data("{}".utf8)))
    }

    func testDoesNotOfferTheVersionThatWasLeft() throws {
        let running = try XCTUnwrap(AppVersion("0.5.0"))
        let left = AppVersion("0.6.0")
        XCTAssertTrue(try XCTUnwrap(left).isUpdate(from: running, left: nil))
        XCTAssertFalse(try XCTUnwrap(left).isUpdate(from: running, left: left))
        XCTAssertTrue(try XCTUnwrap(AppVersion("0.6.1")).isUpdate(from: running, left: left))
        XCTAssertFalse(running.isUpdate(from: running, left: nil))
    }
}
