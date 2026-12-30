import Cocoa
import ServiceManagement
import SwiftUI

final class PanelModel: ObservableObject {
    struct Row: Identifiable {
        let id: Int
        let item: MenuBarItem
        let title: String
        /// On the menu bar to stay, as opposed to hidden or only out while it is in use.
        let isPinned: Bool

        /// Tuck puts hidden system items straight back while they are kept visible, so unpinning one would do nothing.
        var canTogglePin: Bool { !(isPinned && item.isApple && Settings.keepSystemItemsVisible) }
    }

    struct Section: Identifiable {
        let id: String
        let title: String?
        let rows: [Row]
    }

    static let rowHeight: CGFloat = 28
    static let headerHeight: CGFloat = 26
    static let listPadding: CGFloat = 5
    static let maxListHeight: CGFloat = 420

    @Published private(set) var sections: [Section] = []
    @Published var selection = 0
    @Published var collapsed = true
    @Published var update = Updater.State.idle
    /// Bumped every time the panel is shown, so the search field can grab focus again.
    @Published var presentation = 0
    @Published var shortcut: Shortcut?
    @Published private(set) var recordingPrompt = ""
    @Published var isRecordingShortcut = false {
        didSet {
            guard isRecordingShortcut != oldValue else { return }
            recordingPrompt = "Type a shortcut"
            onRecordingChange(isRecordingShortcut)
        }
    }
    @Published var query = "" {
        didSet { rebuild() }
    }

    var items: [MenuBarItem] = [] {
        didSet { rebuild() }
    }
    var screen: NSScreen?

    var onActivate: (MenuBarItem, _ forceClick: Bool) -> Void = { _, _ in }
    var isPinned: (MenuBarItem) -> Bool = { _ in false }
    var onSetPinned: (MenuBarItem, Bool) -> Void = { _, _ in }
    var onToggleCollapsed: () -> Void = {}
    /// Returns false if the shortcut could not be registered.
    var onSetShortcut: (Shortcut?) -> Bool = { _ in false }
    var onRecordingChange: (Bool) -> Void = { _ in }
    var onShowAbout: () -> Void = {}
    var onCheckForUpdates: () -> Void = {}
    var onInstallUpdate: (Release) -> Void = { _ in }
    var onRollBack: (Release) -> Void = { _ in }
    var onFindPrevious: () -> Void = {}
    var onDismissUpdateMessage: () -> Void = {}

    var rows: [Row] { sections.flatMap(\.rows) }

    var listHeight: CGFloat {
        let headers = CGFloat(sections.filter { $0.title != nil }.count) * Self.headerHeight
        let content = max(CGFloat(rows.count), 1) * Self.rowHeight + headers + Self.listPadding * 2
        return min(content, Self.maxListHeight)
    }

    func moveSelection(by delta: Int) {
        let count = rows.count
        guard count > 0 else { return }
        selection = (selection + delta + count) % count
    }

    func activateSelection(forceClick: Bool = false) {
        guard let row = rows.first(where: { $0.id == selection }) else { return }
        onActivate(row.item, forceClick)
    }

    func togglePin(_ row: Row) {
        guard row.canTogglePin else { return }
        onSetPinned(row.item, !row.isPinned)
    }

    func togglePinOfSelection() {
        guard let row = rows.first(where: { $0.id == selection }) else { return }
        togglePin(row)
    }

    func recordShortcut(from event: NSEvent) {
        guard let shortcut = Shortcut(event: event) else {
            if event.keyCode == 53 {
                isRecordingShortcut = false
            } else {
                recordingPrompt = "Include ⌃ or ⌥"
            }
            return
        }
        if onSetShortcut(shortcut) {
            isRecordingShortcut = false
        } else {
            recordingPrompt = "\(shortcut.displayString) is not available"
        }
    }

    private func rebuild() {
        let siblings = Dictionary(grouping: items, by: \.pid).mapValues(\.count)
        let titled = items.map { ($0, Self.title(for: $0, siblings: siblings[$0.pid] ?? 1)) }
        var nextID = 0
        func rows(_ entries: [(MenuBarItem, String)]) -> [Row] {
            entries.map { entry in
                defer { nextID += 1 }
                return Row(id: nextID, item: entry.0, title: entry.1, isPinned: isPinned(entry.0))
            }
        }

        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            let groups: [(String, (MenuBarItem) -> Bool)] = [
                ("Hidden", { $0.visibility(on: self.screen) == .hidden }),
                ("Behind the Notch", { $0.visibility(on: self.screen) == .notch }),
                ("Visible", { $0.visibility(on: self.screen) == .visible && !$0.isApple }),
                ("System", { $0.visibility(on: self.screen) == .visible && $0.isApple }),
            ]
            sections = groups.compactMap { title, belongs in
                let members = titled.filter { belongs($0.0) }
                return members.isEmpty ? nil : Section(id: title, title: title, rows: rows(members))
            }
        } else {
            let ranked = titled
                .compactMap { entry in Fuzzy.score(trimmed, in: entry.1).map { (entry, $0) } }
                .sorted { $0.1 > $1.1 }
                .map(\.0)
            sections = ranked.isEmpty ? [] : [Section(id: "results", title: nil, rows: rows(ranked))]
        }
        selection = 0
    }

    private static func title(for item: MenuBarItem, siblings: Int) -> String {
        let detail = item.detail.map { $0.count > 40 ? $0.prefix(40) + "…" : $0 }
        if item.isApple { return detail ?? item.appName }
        if siblings > 1, let detail, detail != item.appName { return "\(item.appName) — \(detail)" }
        return item.appName
    }
}

struct PanelView: View {
    @ObservedObject var model: PanelModel
    @FocusState private var searchFocused: Bool
    @AppStorage(Settings.showDurationKey) private var showDuration = Settings.defaultShowDuration
    @AppStorage(Settings.keepSystemItemsVisibleKey) private var keepSystemItemsVisible = true
    @AppStorage(Settings.checksForUpdatesKey) private var checksForUpdates = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search menu bar items", text: $model.query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                }
                .opacity(model.isRecordingShortcut ? 0 : 1)
                if model.isRecordingShortcut { recorder }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            Divider()
            list
            Divider()
            if model.update != .idle {
                updateRow
                Divider()
            }
            footer
        }
        .frame(width: 300)
        .onAppear { searchFocused = true }
        .onChange(of: model.presentation) { searchFocused = true }
        .onChange(of: model.isRecordingShortcut) { if !model.isRecordingShortcut { searchFocused = true } }
    }

    private var recorder: some View {
        HStack(spacing: 7) {
            Image(systemName: "keyboard").foregroundStyle(.secondary)
            Text(model.recordingPrompt).lineLimit(1)
            Spacer(minLength: 0)
            Button("Cancel") { model.isRecordingShortcut = false }
                .buttonStyle(.borderless)
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.sections) { section in
                        if let title = section.title {
                            Text(title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 14)
                                .padding(.bottom, 4)
                                .frame(height: PanelModel.headerHeight, alignment: .bottomLeading)
                        }
                        ForEach(section.rows) { row in
                            rowView(row).id(row.id)
                        }
                    }
                    if model.sections.isEmpty {
                        Text(model.query.isEmpty ? "No menu bar items found" : "No matches")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                            .frame(height: PanelModel.rowHeight)
                    }
                }
                .padding(.vertical, PanelModel.listPadding)
            }
            .frame(height: model.listHeight)
            .onChange(of: model.selection) { proxy.scrollTo(model.selection) }
        }
    }

    private func rowView(_ row: PanelModel.Row) -> some View {
        let selected = row.id == model.selection
        // The tap area and the pin button sit side by side, so that a click on the pin can never also open the item.
        return HStack(spacing: 0) {
            HStack(spacing: 8) {
                Group {
                    if let icon = row.item.icon {
                        Image(nsImage: icon).resizable()
                    } else {
                        Image(systemName: "app.dashed").resizable()
                    }
                }
                .frame(width: 18, height: 18)
                Text(row.title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(height: PanelModel.rowHeight)
            .contentShape(Rectangle())
            .onTapGesture { model.onActivate(row.item, NSEvent.modifierFlags.contains(.option)) }
            if row.canTogglePin, selected || row.isPinned { pinButton(row, selected: selected) }
        }
        .foregroundStyle(selected ? Color.white : Color.primary)
        .background {
            RoundedRectangle(cornerRadius: 6)
                .fill(selected ? Color.accentColor : Color.clear)
                .padding(.horizontal, 6)
        }
        .onHover { if $0 { model.selection = row.id } }
    }

    private func pinButton(_ row: PanelModel.Row, selected: Bool) -> some View {
        Button { model.togglePin(row) } label: {
            Image(systemName: row.isPinned ? "pin.fill" : "pin")
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .frame(width: 22, height: PanelModel.rowHeight)
                .padding(.trailing, 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(row.isPinned ? "Unpin and hide (⌘P)" : "Pin to the menu bar (⌘P)")
        .accessibilityLabel(row.isPinned ? "Unpin \(row.title)" : "Pin \(row.title)")
    }

    private var updateRow: some View {
        HStack(spacing: 10) {
            switch model.update {
            case .idle:
                EmptyView()
            case .checking:
                Text("Checking for updates…").foregroundStyle(.secondary)
            case .upToDate:
                Text("Tuck is up to date").foregroundStyle(.secondary)
            case .available(let release):
                Text("Tuck \(release.version.description) is out")
                Spacer(minLength: 0)
                Button("What’s New") { NSWorkspace.shared.open(release.page) }
                Button("Update") { model.onInstallUpdate(release) }
            case .left(let release):
                Text("You rolled back from \(release.version.description)").foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("Update") { model.onInstallUpdate(release) }
            case .findingPrevious:
                Text("Looking for the previous version…").foregroundStyle(.secondary)
            case .previous(let release):
                Text("Go back to \(release.version.description)?")
                Spacer(minLength: 0)
                Button("Cancel") { model.onDismissUpdateMessage() }
                Button("Roll Back") { model.onRollBack(release) }
            case .installing(let release, let isRollback):
                Text("\(isRollback ? "Going back" : "Updating") to \(release.version.description)…").foregroundStyle(.secondary)
            case .failed(let reason, let page):
                Text(reason).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let page {
                    Spacer(minLength: 0)
                    Button("Download") { NSWorkspace.shared.open(page) }
                }
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minHeight: 34)
    }

    private var footer: some View {
        HStack {
            Button(model.collapsed ? "Show Hidden Items" : "Hide Items") { model.onToggleCollapsed() }
                .buttonStyle(.borderless)
            Spacer()
            Menu {
                Picker("Keep Opened Item on Menu Bar For", selection: $showDuration) {
                    Text("5 seconds").tag(5.0)
                    Text("10 seconds").tag(10.0)
                    Text("30 seconds").tag(30.0)
                    Text("1 minute").tag(60.0)
                    Text("5 minutes").tag(300.0)
                    Text("Until I move it back").tag(0.0)
                }
                Toggle("Keep System Items Visible", isOn: $keepSystemItemsVisible)
                Toggle("Launch at Login", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                Divider()
                if let shortcut = model.shortcut {
                    Button("Change Keyboard Shortcut (\(shortcut.displayString))…") { model.isRecordingShortcut = true }
                    Button("Clear Keyboard Shortcut") { _ = model.onSetShortcut(nil) }
                } else {
                    Button("Set Keyboard Shortcut…") { model.isRecordingShortcut = true }
                }
                Divider()
                Button(["About Tuck", AppVersion.running?.description].compactMap { $0 }.joined(separator: " ")) { model.onShowAbout() }
                Button("Check for Updates…") { model.onCheckForUpdates() }
                Toggle("Check for Updates Automatically", isOn: $checksForUpdates)
                Button("Roll Back to Previous Version…") { model.onFindPrevious() }
                Divider()
                Button("Quit Tuck") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
