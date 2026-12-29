import Foundation

enum Relauncher {
    /// Starts a helper that waits for this process to exit, removes `folder` if there is one, and opens `app`.
    /// Opening it any sooner would only bring the running copy forward.
    static func reopenAfterExit(_ app: URL, removing folder: URL? = nil) throws {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = [
            "-c",
            "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; sleep 0.5; [ -z \"$3\" ] || rm -rf \"$3\"; open \"$2\"",
            "sh", String(ProcessInfo.processInfo.processIdentifier), app.path, folder?.path ?? "",
        ]
        try shell.run()
    }
}
