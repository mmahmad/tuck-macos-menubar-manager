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
        let release = try XCTUnwrap(Release(json: json(), for: .selfSigned))
        XCTAssertEqual(release.version.description, "0.3.0")
        XCTAssertEqual(release.zip.absoluteString, "https://github.com/Tuck-0.3.0.zip")
        XCTAssertEqual(release.page.absoluteString, "https://github.com/o/r/releases/tag/v0.3.0")
    }

    func testIgnoresReleasesItCannotInstall() {
        XCTAssertNil(Release(json: json(asset: "Tuck-0.2.0.zip"), for: .selfSigned))
        XCTAssertNil(Release(json: json(tag: "nightly"), for: .selfSigned))
        XCTAssertNil(Release(json: json(scheme: "http"), for: .selfSigned))
        XCTAssertNil(Release(json: Data("{}".utf8), for: .selfSigned))
    }

    // MARK: - The two downloads of a release

    func testCertificateDecidesTheEdition() {
        XCTAssertEqual(Edition(certificateName: "Tuck Release Signing"), .selfSigned)
        XCTAssertEqual(Edition(certificateName: "Developer ID Application: Jane Doe (ABCDE12345)"), .notarized)
        for name in ["", "Apple Development: Jane Doe (ABCDE12345)", "Developer ID Installer: Jane Doe (ABCDE12345)"] {
            XCTAssertNil(Edition(certificateName: name), name)
        }
    }

    /// Up to 0.5.0, Tuck looks for exactly this name.
    func testFileNameThatOlderCopiesLookForStaysTheSame() throws {
        XCTAssertEqual(Edition.selfSigned.fileName(for: try XCTUnwrap(AppVersion("0.6.0"))), "Tuck-0.6.0.zip")
    }

    func testEachEditionFindsItsOwnDownload() throws {
        let both = """
        {"tag_name": "v0.6.0", "html_url": "https://github.com/r", "draft": false, "prerelease": false,
         "assets": [{"name": "Tuck-0.6.0-notarized.zip", "browser_download_url": "https://github.com/notarized"},
                    {"name": "Tuck-0.6.0.zip", "browser_download_url": "https://github.com/own"}]}
        """
        XCTAssertEqual(Release(json: Data(both.utf8), for: .selfSigned)?.zip.lastPathComponent, "own")
        XCTAssertEqual(Release(json: Data(both.utf8), for: .notarized)?.zip.lastPathComponent, "notarized")

        // A notarized copy cannot go back to a release from before notarization.
        let onlyOwn = String(data: json(tag: "v0.5.0", asset: "Tuck-0.5.0.zip"), encoding: .utf8)!
        let releases = try XCTUnwrap(Release.list(json: Data("[\(both),\(onlyOwn)]".utf8), for: .notarized))
        XCTAssertEqual(releases.map(\.version.description), ["0.6.0"])
        XCTAssertNil(Release.previous(to: try XCTUnwrap(AppVersion("0.6.0")), in: releases))
    }

    // MARK: - Rolling back

    private func list(_ versions: String..., prerelease: Bool = false) throws -> [Release] {
        let entries = versions.map { version in
            """
            {"tag_name": "v\(version)", "html_url": "https://github.com/r", "draft": false, "prerelease": \(prerelease),
             "assets": [{"name": "Tuck-\(version).zip", "browser_download_url": "https://github.com/z"}]}
            """
        }
        return try XCTUnwrap(Release.list(json: Data("[\(entries.joined(separator: ","))]".utf8), for: .selfSigned))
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
        XCTAssertEqual(Release.list(json: Data("[]".utf8), for: .selfSigned), [])
        XCTAssertNil(Release.list(json: Data("{}".utf8), for: .selfSigned))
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
