import Cocoa

/// Looks for new versions on GitHub and installs them when the user says so, and goes back to the previous version
/// when asked to. Main thread only.
final class Updater {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        /// The latest release is one the user rolled back from.
        case left(Release)
        case findingPrevious
        /// Waits for the user to confirm the rollback.
        case previous(Release)
        case installing(Release, isRollback: Bool)
        /// `page` is where to get the release by hand, when there is one.
        case failed(String, page: URL?)
    }

    private static let releases = URL(string: "https://api.github.com/repos/mmahmad/tuck-macos-menubar-manager/releases")!
    private static let latestPage = URL(string: "https://github.com/mmahmad/tuck-macos-menubar-manager/releases/latest")!
    private static let checkInterval: TimeInterval = 24 * 60 * 60

    var onChange: (State) -> Void = { _ in }
    /// Called right before Tuck is replaced, and again with false if that failed and Tuck stays open.
    var onReplacing: (Bool) -> Void = { _ in }

    private(set) var state = State.idle {
        didSet { if state != oldValue { onChange(state) } }
    }
    private let current = AppVersion.running
    private let identity = UpdateInstaller.runningIdentity()
    /// Which download of a release to look for. A local build installs none and only needs to notice new versions.
    private var edition: Edition { identity?.edition ?? .selfSigned }
    private let session = URLSession(configuration: .ephemeral)
    private var timer: Timer?
    /// The update to offer. Kept apart from `state`, so that it comes back after another message.
    private var update: Release?

    private var isBusy: Bool {
        switch state {
        case .checking, .findingPrevious, .installing: return true
        default: return false
        }
    }

    /// Checks once a day. The timer runs more often because it stands still while the Mac sleeps.
    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in self?.checkIfDue() }
        checkIfDue()
    }

    private func checkIfDue() {
        guard Settings.checksForUpdates else { return }
        // A last check in the future means the clock was changed.
        let elapsed = Date().timeIntervalSince(Settings.lastUpdateCheck)
        if elapsed < 0 || elapsed >= Self.checkInterval { check(quietly: true) }
    }

    /// A quiet check only speaks up when there is an update.
    func check(quietly: Bool = false) {
        guard !isBusy, let current else { return }
        if !quietly { state = .checking }
        fetch(Self.releases.appendingPathComponent("latest")) { data in
            let release = data.flatMap { Release(json: $0, for: self.edition) }
            if data != nil {
                Settings.lastUpdateCheck = Date()
                self.update = release.flatMap { $0.version.isUpdate(from: current, left: Settings.leftVersion) ? $0 : nil }
            }
            // An update or a rollback may have been started in the meantime. Its buttons must not change under the pointer.
            switch self.state {
            case .findingPrevious, .previous, .installing: return
            default: break
            }
            if data != nil, let update = self.update {
                self.state = .available(update)
            } else if self.state == .checking {
                if data == nil {
                    self.state = .failed("Could not check for updates", page: nil)
                } else {
                    self.showNoUpdate(latest: release, current: current)
                }
            } else if data != nil, case .available = self.state {
                // It was withdrawn.
                self.state = .idle
            }
        }
    }

    private func showNoUpdate(latest: Release?, current: AppVersion) {
        if let latest, latest.version > current {
            state = .left(latest)
        } else {
            state = .upToDate
        }
    }

    /// Installs whatever is the latest release now: a newer one may have come out since `offered` was found.
    func installLatest(offered: Release) {
        guard !isBusy, let current else { return }
        state = .installing(offered, isRollback: false)
        fetch(Self.releases.appendingPathComponent("latest")) { data in
            guard let data else {
                self.state = .failed("Could not check for updates", page: Self.latestPage)
                return
            }
            Settings.lastUpdateCheck = Date()
            let latest = Release(json: data, for: self.edition)
            let isUpdate = latest?.version.isUpdate(from: current, left: Settings.leftVersion) ?? false
            self.update = isUpdate ? latest : nil
            // The version that was left is only installed if that is the one the user clicked.
            if let latest, isUpdate || (latest.version > current && latest.version == offered.version) {
                self.install(latest, over: current)
            } else {
                self.showNoUpdate(latest: latest, current: current)
            }
        }
    }

    /// Looks up the release before the running one, for the user to confirm.
    func findPrevious() {
        guard !isBusy, let current else { return }
        state = .findingPrevious
        fetch(Self.releases.appending(queryItems: [URLQueryItem(name: "per_page", value: "100")])) { data in
            guard let releases = data.flatMap({ Release.list(json: $0, for: self.edition) }) else {
                self.state = .failed("Could not look up the previous version", page: nil)
                return
            }
            if let release = Release.previous(to: current, in: releases) {
                self.state = .previous(release)
            } else {
                self.state = .failed("There is no earlier version to go back to", page: nil)
            }
        }
    }

    /// Calls `completion` on the main thread, with nil if the request failed.
    private func fetch(_ url: URL, completion: @escaping (Data?) -> Void) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        session.dataTask(with: request) { data, response, _ in
            let succeeded = (response as? HTTPURLResponse)?.statusCode == 200
            DispatchQueue.main.async { completion(succeeded ? data : nil) }
        }.resume()
    }

    /// Drops messages that have been read and a rollback that was not confirmed. An available update stays.
    func dismissMessage() {
        switch state {
        case .upToDate, .left, .previous, .failed: state = update.map { .available($0) } ?? .idle
        default: break
        }
    }

    /// Goes back to the release that `findPrevious` found.
    func rollBack(to release: Release) {
        guard !isBusy, let current else { return }
        install(release, over: current)
    }

    private func install(_ release: Release, over current: AppVersion) {
        // Without a release signature there is nothing to check the download against, so leave it to the user.
        guard let requirement = identity?.requirement else {
            NSWorkspace.shared.open(release.page)
            state = update.map { .available($0) } ?? .idle
            return
        }
        // Such as a copy that an administrator installed for a standard account.
        guard UpdateInstaller.canReplace(Bundle.main.bundleURL) else {
            state = .failed(UpdateInstaller.Failure.notReplaceable.localizedDescription, page: release.page)
            return
        }
        state = .installing(release, isRollback: release.version < current)
        session.downloadTask(with: release.zip) { file, response, _ in
            // The file is deleted when this handler returns, so unpack it here. This is not the main thread.
            let result = Result { () -> (app: URL, folder: URL) in
                guard let file, (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                return try Self.prepare(file, for: release, requirement: requirement)
            }
            DispatchQueue.main.async { self.finish(result, release: release) }
        }.resume()
    }

    private static func prepare(_ zip: URL, for release: Release, requirement: SecRequirement) throws -> (app: URL, folder: URL) {
        let folder: URL
        do {
            // On the same disk as Tuck, so that putting the new copy in place is a rename.
            folder = try FileManager.default.url(
                for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: Bundle.main.bundleURL, create: true)
        } catch {
            throw UpdateInstaller.Failure.notReplaceable
        }
        do {
            let app = try UpdateInstaller.unpack(zip, into: folder, expecting: release.version, requirement: requirement)
            return (app, folder)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    private func finish(_ result: Result<(app: URL, folder: URL), Error>, release: Release) {
        do {
            let (app, folder) = try result.get()
            let installed = Bundle.main.bundleURL
            // Icons go back first: once its files are replaced, macOS may stop trusting the running copy to move them.
            onReplacing(true)
            do {
                try UpdateInstaller.replace(installed, with: app, keepingOldIn: folder)
            } catch {
                onReplacing(false)
                // If the old copy could not be put back either, this folder holds the only one.
                if FileManager.default.fileExists(atPath: installed.path) { try? FileManager.default.removeItem(at: folder) }
                throw error
            }
            if let current, release.version < current {
                // After going back twice, the newer of the two versions still has to be remembered.
                Settings.leftVersion = max(current, Settings.leftVersion ?? current)
            }
            // The new copy is in place even if the helper fails to start; then the user has to open Tuck themselves.
            try? Relauncher.reopenAfterExit(installed, removing: folder)
            NSApp.terminate(nil)
        } catch {
            let reason = (error as? UpdateInstaller.Failure)?.errorDescription ?? "Tuck \(release.version) could not be downloaded"
            NSLog("Tuck: installing %@ failed: %@", release.version.description, String(describing: error))
            state = .failed(reason, page: release.page)
        }
    }
}
