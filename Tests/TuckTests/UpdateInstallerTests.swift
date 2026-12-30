import Security
import XCTest
@testable import Tuck

/// The signature tests need `TUCK_SIGNED_APP`, a Tuck.app made by `./build.sh release` with a release key in the
/// keychain. The build check provides one; without it they are skipped.
final class UpdateInstallerTests: XCTestCase {
    private let files = FileManager.default
    private var folder: URL!

    override func setUpWithError() throws {
        folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try files.removeItem(at: folder)
    }

    // MARK: - Replacing

    private func makeFolder(_ name: String, containing text: String) throws -> URL {
        let url = folder.appendingPathComponent(name, isDirectory: true)
        try files.createDirectory(at: url, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url.appendingPathComponent("contents"))
        return url
    }

    private func contents(of url: URL) throws -> String {
        try String(contentsOf: url.appendingPathComponent("contents"), encoding: .utf8)
    }

    func testReplacePutsTheNewCopyInPlace() throws {
        let installed = try makeFolder("Tuck.app", containing: "old")
        let new = try makeFolder("staging/Tuck.app", containing: "new")
        try UpdateInstaller.replace(installed, with: new, keepingOldIn: new.deletingLastPathComponent())
        XCTAssertEqual(try contents(of: installed), "new")
        XCTAssertFalse(files.fileExists(atPath: new.path))
    }

    func testFailedReplaceKeepsTheOldCopy() throws {
        let installed = try makeFolder("Tuck.app", containing: "old")
        let staging = try makeFolder("staging", containing: "")
        let missing = staging.appendingPathComponent("Tuck.app")
        XCTAssertThrowsError(try UpdateInstaller.replace(installed, with: missing, keepingOldIn: staging))
        XCTAssertEqual(try contents(of: installed), "old")
    }

    func testCannotReplaceAnAppInAReadOnlyFolder() throws {
        let installed = try makeFolder("Applications/Tuck.app", containing: "old")
        let parent = installed.deletingLastPathComponent()
        XCTAssertTrue(UpdateInstaller.canReplace(installed))
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: parent.path)
        defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: parent.path) }
        XCTAssertFalse(UpdateInstaller.canReplace(installed))
    }

    // MARK: - Checking signatures

    private func signedApp() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["TUCK_SIGNED_APP"] else {
            throw XCTSkip("TUCK_SIGNED_APP is not set")
        }
        return URL(fileURLWithPath: path)
    }

    private func requirement(of app: URL) throws -> SecRequirement? {
        var code: SecStaticCode?
        XCTAssertEqual(SecStaticCodeCreateWithPath(app as CFURL, [], &code), errSecSuccess)
        return UpdateInstaller.requirementForUpdates(to: try XCTUnwrap(code))
    }

    private func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "\(tool) \(arguments)")
    }

    /// A copy of the signed app with another version number, signed again with `identity`, zipped like a release.
    private func makeUpdate(version: String, signedWith identity: String, requirement: String? = nil) throws -> (app: URL, zip: URL) {
        let source = folder.appendingPathComponent("update-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: source, withIntermediateDirectories: true)
        let app = source.appendingPathComponent("Tuck.app")
        try files.copyItem(at: signedApp(), to: app)
        try run("/usr/bin/plutil", "-replace", "CFBundleShortVersionString", "-string", version, app.path + "/Contents/Info.plist")
        if let requirement {
            try run("/usr/bin/codesign", "--force", "--sign", identity, "-r=\(requirement)", app.path)
        } else {
            try run("/usr/bin/codesign", "--force", "--sign", identity, app.path)
        }
        return (app, try zip(app))
    }

    private func zip(_ app: URL) throws -> URL {
        let zip = folder.appendingPathComponent("\(UUID().uuidString).zip")
        try run("/usr/bin/ditto", "-c", "-k", "--keepParent", app.path, zip.path)
        return zip
    }

    private func unpack(_ zip: URL, expecting version: String) throws -> URL {
        let staging = folder.appendingPathComponent("staging-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        let requirement = try XCTUnwrap(requirement(of: signedApp()))
        return try UpdateInstaller.unpack(zip, into: staging, expecting: XCTUnwrap(AppVersion(version)), requirement: requirement)
    }

    private func assertUnpackFails(_ zip: URL, expecting version: String, with failure: UpdateInstaller.Failure, line: UInt = #line) {
        XCTAssertThrowsError(try unpack(zip, expecting: version), line: line) {
            XCTAssertEqual($0 as? UpdateInstaller.Failure, failure, line: line)
        }
    }

    func testAcceptsAnUpdateSignedWithTheSameKey() throws {
        let update = try makeUpdate(version: "99.0", signedWith: UpdateInstaller.certificateName)
        let app = try unpack(update.zip, expecting: "99.0")
        // Both ways round, since this is also how macOS decides whether a permission still applies.
        try UpdateInstaller.checkSignature(of: app, against: XCTUnwrap(requirement(of: signedApp())))
        try UpdateInstaller.checkSignature(of: signedApp(), against: XCTUnwrap(requirement(of: app)))
    }

    func testRefusesAnUpdateWithAnotherSignature() throws {
        let update = try makeUpdate(version: "99.0", signedWith: "-")
        assertUnpackFails(update.zip, expecting: "99.0", with: .badSignature)
        XCTAssertNil(try requirement(of: update.app), "an ad-hoc signed copy must not install updates")
    }

    func testRefusesAnUpdateThatOnlyClaimsTheRightRequirement() throws {
        let genuine = try signedApp()
        var text: CFString?
        SecRequirementCopyString(try XCTUnwrap(requirement(of: genuine)), [], &text)
        let claim = "designated => \(try XCTUnwrap(text as String?))"
        let update = try makeUpdate(version: "99.0", signedWith: "-", requirement: claim)
        assertUnpackFails(update.zip, expecting: "99.0", with: .badSignature)
    }

    func testRefusesAnUpdateChangedAfterSigning() throws {
        let update = try makeUpdate(version: "99.0", signedWith: UpdateInstaller.certificateName)
        try run("/usr/bin/plutil", "-replace", "CFBundleShortVersionString", "-string", "99.1", update.app.path + "/Contents/Info.plist")
        assertUnpackFails(try zip(update.app), expecting: "99.1", with: .badSignature)
    }

    func testRefusesAnOldVersionOfferedAsANewOne() throws {
        let update = try makeUpdate(version: "0.0.1", signedWith: UpdateInstaller.certificateName)
        assertUnpackFails(update.zip, expecting: "99.0", with: .wrongVersion)
    }

    func testAcceptsAnOldVersionThatWasAskedFor() throws {
        let update = try makeUpdate(version: "0.0.1", signedWith: UpdateInstaller.certificateName)
        _ = try unpack(update.zip, expecting: "0.0.1")
    }

    func testRefusesAFileThatIsNotAZip() throws {
        _ = try signedApp() // Skips here; inside an assertion, a skip counts as a failure.
        let file = folder.appendingPathComponent("page.zip")
        try Data("<html></html>".utf8).write(to: file)
        assertUnpackFails(file, expecting: "99.0", with: .unpacking)
    }
}
