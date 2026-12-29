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
}
