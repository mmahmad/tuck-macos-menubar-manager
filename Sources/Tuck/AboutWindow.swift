import Cocoa

/// The standard macOS About window, showing which version is running.
enum AboutWindow {
    private static let homepage = URL(string: "https://github.com/mmahmad/tuck-macos-menubar-manager")!

    static func show() {
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        var options: [NSApplication.AboutPanelOptionKey: Any] = [
            // Leaves out the build number, which macOS would add in brackets.
            .version: "",
            .credits: NSAttributedString(string: "Tuck on GitHub", attributes: [
                .link: homepage,
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .paragraphStyle: centered,
            ]),
        ]
        // Tuck has no app icon, so use the one from the menu bar rather than the blank default.
        if let icon = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: "Tuck")?
            .withSymbolConfiguration(.init(pointSize: 64, weight: .regular)) {
            options[.applicationIcon] = icon
        }
        // Tuck has no Dock icon and is never the active app by itself, so the window would open behind others.
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: options)
    }
}
