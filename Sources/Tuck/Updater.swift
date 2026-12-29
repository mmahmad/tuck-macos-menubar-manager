import Cocoa

/// Looks for new versions on GitHub and installs them when the user says so. Main thread only.
final class Updater {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        case installing(Release)
        /// `page` is where to get the update by hand, when there is one.
        case failed(String, page: URL?)
    }

    private static let latestRelease = URL(string: "https://api.github.com/repos/mmahmad/tuck-macos-menubar-manager/releases/latest")!
    private static let checkInterval: TimeInterval = 24 * 60 * 60

    var onChange: (State) -> Void = { _ in }
    /// Called right before Tuck is replaced, and again with false if that failed and Tuck stays open.
    var onReplacing: (Bool) -> Void = { _ in }

    private(set) var state = State.idle {
        didSet { if state != oldValue { onChange(state) } }
    }
    private let current = AppVersion(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
    private let requirement = UpdateInstaller.requirementForUpdates()
    private let session = URLSession(configuration: .ephemeral)
    private var timer: Timer?

    private var isBusy: Bool {
        switch state {
        case .checking, .installing: return true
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
        if case .available = state { return }
        // A last check in the future means the clock was changed.
        let elapsed = Date().timeIntervalSince(Settings.lastUpdateCheck)
        if elapsed < 0 || elapsed >= Self.checkInterval { check(quietly: true) }
    }

    /// A quiet check only speaks up when there is an update.
    func check(quietly: Bool = false) {
        guard !isBusy, let current else { return }
        if !quietly { state = .checking }
        var request = URLRequest(url: Self.latestRelease, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        session.dataTask(with: request) { data, response, _ in
            let succeeded = (response as? HTTPURLResponse)?.statusCode == 200
            let release = succeeded ? data.flatMap(Release.init(json:)) : nil
            DispatchQueue.main.async {
                if succeeded { Settings.lastUpdateCheck = Date() }
                // An update may have been started from an earlier result in the meantime.
                if case .installing = self.state { return }
                if let release, release.version > current {
                    self.state = .available(release)
                } else if self.state == .checking {
                    self.state = succeeded ? .upToDate : .failed("Could not check for updates", page: nil)
                }
            }
        }.resume()
    }

    /// Drops messages that have been read. An available update stays.
    func dismissMessage() {
        switch state {
        case .upToDate, .failed: state = .idle
        default: break
        }
    }

    func install(_ release: Release) {
        guard !isBusy else { return }
        // Without a release signature there is nothing to check the download against, so leave it to the user.
        guard let requirement else {
            NSWorkspace.shared.open(release.page)
            return
        }
        // Such as a copy that an administrator installed for a standard account.
        guard UpdateInstaller.canReplace(Bundle.main.bundleURL) else {
            state = .failed(UpdateInstaller.Failure.notReplaceable.localizedDescription, page: release.page)
            return
        }
        state = .installing(release)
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
            // The update is in place even if the helper fails to start; then the user has to open Tuck themselves.
            try? UpdateInstaller.reopenAfterExit(installed, removing: folder)
            NSApp.terminate(nil)
        } catch {
            let reason = (error as? UpdateInstaller.Failure)?.errorDescription ?? "The update could not be downloaded"
            NSLog("Tuck: update to %@ failed: %@", release.version.description, String(describing: error))
            state = .failed(reason, page: release.page)
        }
    }
}
