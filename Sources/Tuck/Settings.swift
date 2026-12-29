import Foundation

enum Settings {
    static let collapsedKey = "collapsed"
    static let showDurationKey = "showDuration"
    static let keepSystemItemsVisibleKey = "keepSystemItemsVisible"
    static let shortcutKey = "shortcut"
    static let checksForUpdatesKey = "checksForUpdates"
    private static let lastUpdateCheckKey = "lastUpdateCheck"
    static let defaultShowDuration: Double = 30

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            collapsedKey: true,
            showDurationKey: defaultShowDuration,
            keepSystemItemsVisibleKey: true,
            checksForUpdatesKey: true,
        ])
    }

    static var collapsed: Bool {
        get { UserDefaults.standard.bool(forKey: collapsedKey) }
        set { UserDefaults.standard.set(newValue, forKey: collapsedKey) }
    }

    /// System-wide shortcut that toggles the panel. Unset until the user records one.
    static var shortcut: Shortcut? {
        get { UserDefaults.standard.dictionary(forKey: shortcutKey).flatMap(Shortcut.init(propertyList:)) }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue.propertyList, forKey: shortcutKey)
            } else {
                UserDefaults.standard.removeObject(forKey: shortcutKey)
            }
        }
    }

    /// Seconds an item opened from the panel stays on the menu bar; 0 leaves it there.
    static var showDuration: Double { UserDefaults.standard.double(forKey: showDurationKey) }
    static var keepSystemItemsVisible: Bool { UserDefaults.standard.bool(forKey: keepSystemItemsVisibleKey) }
    static var checksForUpdates: Bool { UserDefaults.standard.bool(forKey: checksForUpdatesKey) }

    static var lastUpdateCheck: Date {
        get { UserDefaults.standard.object(forKey: lastUpdateCheckKey) as? Date ?? .distantPast }
        set { UserDefaults.standard.set(newValue, forKey: lastUpdateCheckKey) }
    }
}
