import Foundation
import Security

/// Unpacks, checks and installs a downloaded copy of Tuck.
///
/// A release is trusted because of who signed it, not because of where it came from: it has to satisfy the
/// designated requirement of the copy that is already running, which names Tuck's release certificate. macOS uses
/// the same requirement to decide whether the new copy keeps the Accessibility permission.
enum UpdateInstaller {
    enum Failure: LocalizedError {
        case unpacking
        case badSignature
        case wrongVersion
        case notReplaceable

        var errorDescription: String? {
            switch self {
            case .unpacking: return "The download could not be unpacked"
            case .badSignature: return "The download is not signed by Tuck's developer"
            case .wrongVersion: return "The download is not the expected version"
            case .notReplaceable: return "Tuck cannot replace itself here"
            }
        }
    }

    /// Common name of the certificate that `scripts/create-signing-key.sh` makes.
    static let certificateName = "Tuck Release Signing"

    /// What an update has to satisfy to replace the running copy. Nil if this is not a signed release: an ad-hoc
    /// signature matches nothing but itself, and a local build is signed with a different certificate.
    static func requirementForUpdates() -> SecRequirement? {
        var code: SecCode?
        var staticCode: SecStaticCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        return requirementForUpdates(to: staticCode)
    }

    static func requirementForUpdates(to installed: SecStaticCode) -> SecRequirement? {
        var information: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(installed, flags, &information) == errSecSuccess,
              let certificates = (information as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let leaf = certificates.first else { return nil }
        var name: CFString?
        SecCertificateCopyCommonName(leaf, &name)
        guard name as String? == certificateName else { return nil }
        var requirement: SecRequirement?
        SecCodeCopyDesignatedRequirement(installed, [], &requirement)
        return requirement
    }

    /// Unpacks `zip` into `folder` and returns the app inside once it has passed every check.
    static func unpack(_ zip: URL, into folder: URL, expecting version: AppVersion, requirement: SecRequirement) throws -> URL {
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, folder.path]
        ditto.standardOutput = FileHandle.nullDevice
        ditto.standardError = FileHandle.nullDevice
        try ditto.run()
        ditto.waitUntilExit()

        let app = folder.appendingPathComponent("Tuck.app", isDirectory: true)
        let type = try? FileManager.default.attributesOfItem(atPath: app.path)[.type] as? FileAttributeType
        guard ditto.terminationStatus == 0, type == .typeDirectory else { throw Failure.unpacking }

        try checkSignature(of: app, against: requirement)
        // Without this, an old release offered as a new one would bring its fixed bugs back.
        let plist = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard let found = plist?["CFBundleShortVersionString"] as? String, AppVersion(found) == version else {
            throw Failure.wrongVersion
        }
        return app
    }

    static func checkSignature(of app: URL, against requirement: SecRequirement) throws {
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else { throw Failure.badSignature }
    }

    /// Moving the app away takes write access to both the app and the folder it is in.
    static func canReplace(_ installed: URL) -> Bool {
        [installed, installed.deletingLastPathComponent()].allSatisfy { FileManager.default.isWritableFile(atPath: $0.path) }
    }

    /// Puts `new` in the place of `installed`, or leaves `installed` as it was. The old copy ends up in `folder`,
    /// which must be on the same disk so that each step is a rename.
    static func replace(_ installed: URL, with new: URL, keepingOldIn folder: URL) throws {
        let files = FileManager.default
        let old = folder.appendingPathComponent("Old Tuck.app", isDirectory: true)
        do {
            try files.moveItem(at: installed, to: old)
        } catch {
            throw Failure.notReplaceable
        }
        do {
            try files.moveItem(at: new, to: installed)
        } catch {
            try files.moveItem(at: old, to: installed)
            throw Failure.notReplaceable
        }
    }

    /// Starts a helper that waits for this process to exit, removes `folder` and opens `app`. Opening it any sooner
    /// would only bring the running copy forward.
    static func reopenAfterExit(_ app: URL, removing folder: URL) throws {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = [
            "-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; sleep 0.5; rm -rf \"$2\"; open \"$3\"",
            "sh", String(ProcessInfo.processInfo.processIdentifier), folder.path, app.path,
        ]
        try shell.run()
    }
}
