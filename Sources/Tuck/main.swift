import ApplicationServices
import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: StatusBarController?
    private var trustTimer: Timer?
    private var accessWindow: AccessWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.registerDefaults()
        // Reading and pressing other apps' menu bar items both go through the accessibility API.
        if AXIsProcessTrusted() {
            controller = StatusBarController()
            return
        }
        accessWindow = AccessWindow()
        accessWindow?.show()
        trustTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard AXIsProcessTrusted() else { return }
            timer.invalidate()
            self?.accessWindow?.close()
            self?.accessWindow = nil
            self?.controller = StatusBarController()
        }
    }

    /// Opening Tuck again brings the window back if it was closed or covered.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        accessWindow?.show()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.returnShownItemsNow()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
