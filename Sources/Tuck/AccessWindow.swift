import ApplicationServices
import Cocoa
import SwiftUI

/// Shown while Tuck has no Accessibility access. Tuck puts nothing on the menu bar until then, so without this
/// window it would look as if opening the app did nothing.
final class AccessWindow {
    private static let settingsPane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    private let window: NSWindow

    init() {
        window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Tuck"
        window.isReleasedWhenClosed = false
        // Stays in view next to System Settings, which is where the instructions are needed.
        window.level = .floating
        let hosting = NSHostingController(rootView: AccessView(onOpenSettings: Self.openSettings, onReset: Self.reset))
        hosting.sizingOptions = [.preferredContentSize]
        window.contentViewController = hosting
    }

    func show() {
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window.close()
    }

    private static func openSettings() {
        // Asking is what adds Tuck to the list. macOS may show its own dialog as well.
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(prompt)
        NSWorkspace.shared.open(settingsPane)
    }

    /// Removes Tuck's entry from the Accessibility list and starts Tuck again, so that macOS adds a fresh one. An
    /// entry made for a copy with another signature still looks switched on there, but does not count for this copy.
    /// Returns false if that did not work.
    private static func reset() -> Bool {
        guard let identifier = Bundle.main.bundleIdentifier else { return false }
        let tccutil = Process()
        tccutil.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        tccutil.arguments = ["reset", "Accessibility", identifier]
        do {
            try tccutil.run()
            tccutil.waitUntilExit()
            guard tccutil.terminationStatus == 0 else { return false }
            try Relauncher.reopenAfterExit(Bundle.main.bundleURL)
        } catch {
            return false
        }
        NSApp.terminate(nil)
        return true
    }
}

private struct AccessView: View {
    let onOpenSettings: () -> Void
    let onReset: () -> Bool
    @State private var resetFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tuck needs Accessibility access").font(.headline)
            Text("Tuck uses it to find, open and move menu bar icons. Switch Tuck on in System Settings → Privacy & Security → Accessibility. Its icon then appears in the menu bar.")
            HStack {
                Button("Open System Settings") { onOpenSettings() }
                    .keyboardShortcut(.defaultAction)
                Button("Quit Tuck") { NSApp.terminate(nil) }
            }
            Divider()
            Text("Is Tuck already switched on there?").font(.headline)
            Text("Then that entry belongs to an older copy of Tuck. Resetting removes it and reopens Tuck, so you can switch it on again.")
            Button("Reset Access and Reopen") { resetFailed = !onReset() }
            if resetFailed {
                Text("That did not work. Select Tuck in the list, remove it with the − button, then open Tuck again.")
                    .foregroundStyle(.red)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 400, alignment: .leading)
    }
}
