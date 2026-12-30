import Cocoa

/// Owns Tuck's two status items: the main icon with the search panel, and the separator that
/// hides everything to its left by growing wide enough to push it off screen.
final class StatusBarController: NSObject {
    private static let expandedLength: CGFloat = 12
    private static let collapsedLength: CGFloat = 10_000
    private static let mainName = "TuckMain"
    private static let separatorName = "TuckSeparator"

    /// An item pulled out of the hidden section because the user opened it from the panel.
    private struct ShownItem {
        let element: AXUIElement
        let pid: pid_t
        var timer: Timer?
    }

    private let scanner = MenuBarScanner()
    private let model = PanelModel()
    private let panel: PanelController
    private let hotKey = HotKey()
    private let updater = Updater()
    private let mainItem: NSStatusItem
    private let separator: NSStatusItem
    /// Moves replay mouse events, so they must never interleave.
    private let moveQueue = DispatchQueue(label: "tuck.mover")
    private var shownItems: [ShownItem] = []
    /// Where each item that is out, on its way out or on its way back belongs. Main thread only.
    private var homes: [HomeOrder.Away<AXUIElement>] = []
    private var isQuitting = false
    private var rehideMonitor: Any?

    private var screen: NSScreen? { mainItem.button?.window?.screen ?? NSScreen.screens.first }

    override init() {
        Self.seedPositionsIfNeeded(using: scanner)
        panel = PanelController(model: model)
        // The main icon is created first so it ends up to the right of the separator.
        mainItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        mainItem.autosaveName = Self.mainName
        separator = NSStatusBar.system.statusItem(withLength: Self.expandedLength)
        separator.autosaveName = Self.separatorName
        super.init()

        if let button = mainItem.button {
            button.image = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: "Tuck")
            if button.image == nil { button.title = "≡" }
            button.target = self
            button.action = #selector(togglePanel)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }
        if let button = separator.button {
            button.title = "│"
            button.alphaValue = 0.4
            button.target = self
            button.action = #selector(toggleCollapsed)
            button.toolTip = "Items to the left of this line are hidden by Tuck. ⌘-drag icons across it."
        }

        model.collapsed = Settings.collapsed
        model.onActivate = { [weak self] item, forceClick in
            self?.panel.close()
            self?.open(item, forceClick: forceClick)
        }
        model.isPinned = { [weak self] in self?.isPinned($0) ?? false }
        model.onSetPinned = { [weak self] item, pinned in
            self?.panel.close()
            self?.setPinned(item, pinned)
        }
        model.onToggleCollapsed = { [weak self] in
            self?.panel.close()
            self?.toggleCollapsed()
        }

        model.shortcut = Settings.shortcut
        model.onSetShortcut = { [weak self] shortcut in
            guard let self, self.hotKey.register(shortcut) else { return false }
            Settings.shortcut = shortcut
            self.model.shortcut = shortcut
            return true
        }
        // While recording, the current shortcut has to reach the panel instead of toggling it.
        model.onRecordingChange = { [weak self] recording in
            self?.hotKey.register(recording ? nil : Settings.shortcut)
        }
        hotKey.onPress = { [weak self] in self?.togglePanel() }
        hotKey.register(Settings.shortcut)

        updater.onChange = { [weak self] in self?.model.update = $0 }
        updater.onReplacing = { [weak self] replacing in
            if replacing { self?.returnShownItemsNow() } else { self?.isQuitting = false }
        }
        model.onShowAbout = { [weak self] in
            self?.panel.close()
            AboutWindow.show()
        }
        model.onCheckForUpdates = { [weak self] in self?.updater.check() }
        model.onInstallUpdate = { [weak self] in self?.updater.installLatest(offered: $0) }
        model.onRollBack = { [weak self] in self?.updater.rollBack(to: $0) }
        model.onFindPrevious = { [weak self] in self?.updater.findPrevious() }
        model.onDismissUpdateMessage = { [weak self] in self?.updater.dismissMessage() }
        updater.start()

        // Status item windows are positioned asynchronously, so collapse once they have settled.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.applyCollapsed()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.rescan() }
        }
    }

    /// On first launch, puts the separator just right of the right-most third-party icon so that
    /// every third-party icon starts out hidden. macOS stores a status item's position as its
    /// distance from the right edge of the screen.
    private static func seedPositionsIfNeeded(using scanner: MenuBarScanner) {
        let defaults = UserDefaults.standard
        let separatorKey = "NSStatusItem Preferred Position \(separatorName)"
        guard defaults.object(forKey: separatorKey) == nil else { return }

        scanner.refreshSynchronously()
        var position: CGFloat = 400
        if let screen = NSScreen.screens.first,
           let rightmost = scanner.items.filter({ !$0.isApple }).map(\.frame.maxX).max() {
            position = max(screen.frame.maxX - rightmost, 4)
        }
        defaults.set(position - 1, forKey: separatorKey)
        defaults.set(position - 2, forKey: "NSStatusItem Preferred Position \(mainName)")
    }

    // MARK: - Hiding

    private func setSeparatorCollapsed(_ collapse: Bool) {
        separator.length = collapse ? Self.collapsedLength : Self.expandedLength
    }

    private func applyCollapsed() {
        defer { model.collapsed = Settings.collapsed }
        guard Settings.collapsed else { return setSeparatorCollapsed(false) }
        // Growing a separator that sits right of the main icon would push Tuck itself off screen.
        if let main = mainItem.button?.window?.frame, let sep = separator.button?.window?.frame, sep.minX > main.minX {
            Settings.collapsed = false
            setSeparatorCollapsed(false)
            NSSound.beep()
            return
        }
        setSeparatorCollapsed(true)
    }

    @objc private func toggleCollapsed() {
        disarmRehide()
        Settings.collapsed.toggle()
        applyCollapsed()
    }

    // MARK: - Panel

    @objc private func togglePanel() {
        if panel.isVisible { return panel.close() }
        guard let anchor = mainItem.button?.window?.frame else { return }
        updater.dismissMessage()
        model.screen = screen
        model.items = scanner.items
        panel.show(below: anchor, on: screen)
        rescan()
    }

    private func rescan(rescuingSystemItems: Bool = true) {
        scanner.refresh {
            self.model.screen = self.screen
            self.model.items = self.scanner.items
            self.logDiagnostics()
            if rescuingSystemItems { self.rescueSystemItems() }
        }
    }

    /// Wi-Fi, Sound and friends that ended up left of the separator are moved back out next to Tuck.
    private func rescueSystemItems() {
        guard Settings.keepSystemItemsVisible else { return }
        let screen = self.screen
        // Right-most first: each one lands directly right of Tuck, which preserves their order.
        let stranded = scanner.items.filter { $0.isApple && $0.visibility(on: screen) == .hidden }
        guard !stranded.isEmpty else { return }
        moveQueue.async {
            for item in stranded { _ = self.relocate(item.element, toVisibleSide: true) }
            DispatchQueue.main.async { self.rescan(rescuingSystemItems: false) }
        }
    }

    // MARK: - Moving items

    private struct BarFrames {
        let main: CGRect
        let separator: CGRect
        let screen: NSScreen?
    }

    /// Where Tuck's own items are right now. Off the main thread this returns nil once Tuck is quitting, which
    /// stops any move still in progress so that it cannot interfere with `returnShownItemsNow`.
    private func barFrames() -> BarFrames? {
        guard Thread.isMainThread else {
            return DispatchQueue.main.sync { self.isQuitting ? nil : self.barFrames() }
        }
        guard let main = mainItem.button?.window?.frame, let sep = separator.button?.window?.frame else { return nil }
        return BarFrames(main: main, separator: sep, screen: screen)
    }

    /// Gives the menu bar time to settle after a move. The main thread has to keep its run loop going meanwhile,
    /// or it would not learn that Tuck's own items shifted.
    private func settle() {
        if Thread.isMainThread {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
        } else {
            usleep(300_000)
        }
    }

    /// Moves an item across the separator and confirms it arrived. On its way back it goes beside its old neighbours.
    /// With `crossing`, an item that is on screen only because the hidden section is showing does not count as arrived.
    /// Must run on `moveQueue`, or on the main thread once that queue has stopped.
    private func relocate(_ element: AXUIElement, toVisibleSide: Bool, crossing: Bool = false) -> Bool {
        func arrived() -> (done: Bool, frame: CGRect, bar: BarFrames)? {
            guard let frame = AX.frame(element), let bar = barFrames() else { return nil }
            let done = toVisibleSide
                ? MenuBarItem.visibility(of: frame, on: bar.screen) == .visible && (!crossing || frame.midX > bar.separator.minX)
                : frame.midX < bar.separator.minX
            return (done, frame, bar)
        }

        for attempt in 0..<3 {
            guard let state = arrived() else { return false }
            if state.done { return true }
            var moved = false
            // The last attempt goes straight to the separator, in case the neighbour is what makes the move fail.
            if !toVisibleSide, attempt < 2, let home = homeDestination(of: element, separator: state.bar.separator) {
                moved = Mover.move(itemAt: state.frame, to: home)
            }
            if !moved {
                moved = Mover.move(itemAt: state.frame, to: toVisibleSide ? .rightOf(state.bar.main) : .leftOf(state.bar.separator))
            }
            guard moved else { return false }
            settle()
        }
        return arrived()?.done ?? false
    }

    // MARK: - Remembering places

    /// Records the hidden section's order just before `element` leaves it. Must run on `moveQueue`.
    private func rememberHome(of element: AXUIElement, among candidates: [AXUIElement]) {
        guard let bar = barFrames() else { return }
        let present = candidates
            .compactMap { candidate in AX.frame(candidate, timeout: 0.4).map { (element: candidate, x: $0.midX) } }
            .filter { $0.x < bar.separator.minX }
            .sorted { $0.x < $1.x }
            .map(\.element)
        let isHidden = present.contains { CFEqual($0, element) }
        DispatchQueue.main.sync {
            // Opened twice in quick succession: it is already out, and its place is already known.
            if !isHidden, self.homes.contains(where: { CFEqual($0.item, element) }) { return }
            self.forgetHome(of: element)
            let order = HomeOrder.complete(present: present, away: self.homes, same: { CFEqual($0, $1) })
            self.homes.append(HomeOrder.Away(item: element, order: order))
        }
    }

    private func forgetHome(of element: AXUIElement) {
        homes.removeAll { CFEqual($0.item, element) }
    }

    /// The place beside the nearest old neighbour that is still hidden, or nil if the separator is the best there is.
    private func homeDestination(of element: AXUIElement, separator: CGRect) -> Mover.Destination? {
        let homes = Thread.isMainThread ? self.homes : DispatchQueue.main.sync { self.homes }
        guard let home = homes.first(where: { CFEqual($0.item, element) }) else { return nil }
        // Neighbours that quit have no frame; ones that are out, or were dragged out, are right of the separator.
        func hiddenFrame(_ neighbour: AXUIElement) -> CGRect? {
            guard let frame = AX.frame(neighbour, timeout: 0.4), frame.width > 0, frame.midX < separator.minX else { return nil }
            return frame
        }
        let spot = HomeOrder.spot(for: element, in: home.order, same: { CFEqual($0, $1) }, isPresent: { hiddenFrame($0) != nil })
        switch spot {
        case .leftOf(let neighbour): return hiddenFrame(neighbour).map { .leftOf($0) }
        case .rightOf(let neighbour): return hiddenFrame(neighbour).map { .rightOf($0) }
        case .separator: return nil
        }
    }

    // MARK: - Opening items

    private func open(_ item: MenuBarItem, forceClick: Bool) {
        if item.visibility(on: screen) == .visible {
            // Opening an item that is already out on loan restarts its countdown.
            if shownItems.contains(where: { CFEqual($0.element, item.element) }) { scheduleReturn(of: item) }
            Activator.press(item, forceClick: forceClick)
            return
        }
        // A tucked-away item's menu would open off screen, so put just that icon on the menu bar first.
        let candidates = scanner.items.map(\.element)
        moveQueue.async {
            self.rememberHome(of: item.element, among: candidates)
            let moved = self.relocate(item.element, toVisibleSide: true)
            DispatchQueue.main.async {
                guard !self.isQuitting else { return }
                if moved {
                    self.scheduleReturn(of: item)
                    Activator.press(item, forceClick: forceClick)
                } else {
                    self.forgetHome(of: item.element)
                    self.openByRevealingEverything(item, forceClick: forceClick)
                }
            }
        }
    }

    private func scheduleReturn(of item: MenuBarItem) {
        if let index = shownItems.firstIndex(where: { CFEqual($0.element, item.element) }) {
            shownItems[index].timer?.invalidate()
            shownItems.remove(at: index)
        }
        let duration = Settings.showDuration
        guard duration > 0 else { return forgetHome(of: item.element) }
        let element = item.element
        let timer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            self?.returnItem(element)
        }
        shownItems.append(ShownItem(element: element, pid: item.pid, timer: timer))
    }

    /// Lets an item that is out on loan stay out.
    private func cancelReturn(of element: AXUIElement) {
        shownItems.filter { CFEqual($0.element, element) }.forEach { $0.timer?.invalidate() }
        shownItems.removeAll { CFEqual($0.element, element) }
        forgetHome(of: element)
    }

    private func returnItem(_ element: AXUIElement) {
        guard let index = shownItems.firstIndex(where: { CFEqual($0.element, element) }) else { return }
        // Pulling the icon away from under an open menu or popover would be rude; check back shortly.
        if Activator.hasOpenMenu(pid: shownItems[index].pid) {
            shownItems[index].timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
                self?.returnItem(element)
            }
            return
        }
        shownItems.remove(at: index)
        moveQueue.async {
            _ = self.relocate(element, toVisibleSide: false)
            // Forgotten only now, so that an item opened in the meantime still knew this one was out. When Tuck is
            // quitting the move was cut short, and `returnShownItemsNow` needs the place to finish the job.
            DispatchQueue.main.sync { if !self.isQuitting { self.forgetHome(of: element) } }
        }
    }

    // MARK: - Pinning

    /// An item is pinned when it is right of the separator to stay. Nothing is stored: macOS remembers where each icon
    /// is, so this also holds after a restart and for icons that the user ⌘-dragged across by hand.
    private func isPinned(_ item: MenuBarItem) -> Bool {
        // One that is behind the notch can still be pinned, which moves it next to Tuck where there is room.
        guard let bar = barFrames(), item.frame.midX > bar.separator.minX,
              item.visibility(on: bar.screen) == .visible else { return false }
        return !homes.contains { CFEqual($0.item, item.element) }
    }

    private func setPinned(_ item: MenuBarItem, _ pinned: Bool) {
        let element = item.element
        cancelReturn(of: element)
        moveQueue.async {
            let moved = self.relocate(element, toVisibleSide: pinned, crossing: true)
            DispatchQueue.main.async {
                guard !self.isQuitting else { return }
                // If the item was still being opened when it was pinned, its return was scheduled only just now.
                self.cancelReturn(of: element)
                if !moved { NSSound.beep() }
                self.rescan(rescuingSystemItems: false)
            }
        }
    }

    // MARK: - Quitting

    /// Puts every item that is out on loan back before Tuck quits, so nothing is left stranded.
    func returnShownItemsNow() {
        isQuitting = true
        shownItems.forEach { $0.timer?.invalidate() }
        shownItems.removeAll()
        guard !homes.isEmpty else { return }

        // Let a move that is under way stop first. It may be waiting for the main thread, so keep the run loop going.
        let stopped = DispatchSemaphore(value: 0)
        moveQueue.async { stopped.signal() }
        let deadline = Date(timeIntervalSinceNow: 2)
        while stopped.wait(timeout: .now()) == .timedOut, Date() < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        }

        // `homes` also covers items that were still on their way out or back. Each one stays listed until the end;
        // what counts as a neighbour is decided by where items really are.
        for home in homes { _ = relocate(home.item, toVisibleSide: false) }
        homes.removeAll()
    }

    /// Fallback for items that refuse to be moved: show the whole hidden section while the item is in use.
    private func openByRevealingEverything(_ item: MenuBarItem, forceClick: Bool) {
        setSeparatorCollapsed(false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            Activator.press(item, forceClick: forceClick)
            self.armRehide(ignoringClicksIn: item.pid)
        }
    }

    /// Hides the section again on the next click that lands outside the opened app's own menu or popover.
    private func armRehide(ignoringClicksIn pid: pid_t) {
        disarmRehide()
        let armedAt = Date()
        rehideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, Date().timeIntervalSince(armedAt) > 0.5 else { return }
            if let location = CGEvent(source: nil)?.location, Activator.windowOwner(at: location) == pid { return }
            self.disarmRehide()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.applyCollapsed() }
        }
    }

    private func disarmRehide() {
        if let rehideMonitor { NSEvent.removeMonitor(rehideMonitor) }
        rehideMonitor = nil
    }

    // MARK: - Misc

    /// With `-debug YES` on the command line, writes what the scanner sees to ~/Library/Logs/Tuck.log.
    private func logDiagnostics() {
        guard UserDefaults.standard.bool(forKey: "debug") else { return }
        var lines = ["--- \(Date())  collapsed=\(Settings.collapsed) onLoan=\(shownItems.count)"]
        lines.append("main=\(mainItem.button?.window?.frame ?? .zero) separator=\(separator.button?.window?.frame ?? .zero)")
        for item in scanner.items {
            lines.append("\(item.visibility(on: screen)) x=\(Int(item.frame.minX)) w=\(Int(item.frame.width)) \(item.bundleID ?? item.appName) [\(item.detail ?? "-")]")
        }
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Tuck.log")
        let text = lines.joined(separator: "\n") + "\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(text.utf8))
            try? handle.close()
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
