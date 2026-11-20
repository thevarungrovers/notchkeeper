import Foundation

/// Looks for a newer version tag (v1.2.3) on the GitHub repository the app was
/// built from. It tries anonymous HTTPS first, which works once the repository
/// is public, then the build's own git remote, which works for a private
/// repository through the user's SSH key. It never prompts for credentials.
final class UpdateChecker: ObservableObject {
    enum Result: Equatable {
        case upToDate
        case available(String)
    }

    /// The outcome of the last successful check, kept across launches.
    @Published private(set) var result: Result?
    /// True when the most recent attempt couldn't reach the repository.
    @Published private(set) var lastCheckFailed = false
    @Published private(set) var lastChecked: Date?
    @Published private(set) var checking = false

    let currentVersion: String
    /// "owner/repo", written into Info.plist by build.sh. Empty when unknown.
    let repository: String
    private let remote: String
    private let defaults = UserDefaults.standard
    private var timer: Timer?

    static let checkInterval: TimeInterval = 24 * 60 * 60

    init(
        currentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
        repository: String = Bundle.main.object(forInfoDictionaryKey: "NKUpdateRepository") as? String ?? "",
        remote: String = Bundle.main.object(forInfoDictionaryKey: "NKUpdateRemote") as? String ?? ""
    ) {
        self.currentVersion = currentVersion
        self.repository = repository
        self.remote = remote
        lastChecked = defaults.object(forKey: "lastUpdateCheck") as? Date
        if let latest = defaults.string(forKey: "latestVersion") {
            result = Self.isNewer(latest, than: currentVersion) ? .available(latest) : .upToDate
        }
    }

    var isConfigured: Bool { !repository.isEmpty && !currentVersion.isEmpty }

    var latestTagURL: URL? {
        guard case .available(let version) = result else { return nil }
        return URL(string: "https://github.com/\(repository)/releases/tag/v\(version)")
    }

    /// Checks shortly after launch, then once a day while enabled.
    func start() {
        timer?.invalidate()
        guard isConfigured else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in
            self?.checkIfDue()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.checkIfDue() }
    }

    private func checkIfDue() {
        guard AppSettings.shared.checkForUpdates else { return }
        if let last = lastChecked, Date().timeIntervalSince(last) < Self.checkInterval { return }
        check()
    }

    func check() {
        guard isConfigured, !checking else { return }
        checking = true
        let urls = candidateURLs()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let latest = urls.lazy.compactMap(Self.latestTag(at:)).first
            DispatchQueue.main.async { self?.finish(latest) }
        }
    }

    private func finish(_ latest: String?) {
        checking = false
        lastCheckFailed = latest == nil
        guard let latest else { return }
        lastChecked = Date()
        defaults.set(lastChecked, forKey: "lastUpdateCheck")
        defaults.set(latest, forKey: "latestVersion")
        result = Self.isNewer(latest, than: currentVersion) ? .available(latest) : .upToDate
    }

    private func candidateURLs() -> [String] {
        var urls = ["https://github.com/\(repository).git"]
        if !remote.isEmpty, !urls.contains(remote) { urls.append(remote) }
        return urls
    }

    // MARK: git

    /// The highest vX.Y.Z tag at a git URL, or nil if the URL can't be read.
    static func latestTag(at url: String) -> String? {
        guard developerToolsInstalled() else { return nil }
        guard let output = run("/usr/bin/git", [
            "-c", "credential.helper=",
            "ls-remote", "--tags", "--refs", url,
        ]) else { return nil }
        let versions = output.split(separator: "\n").compactMap { line -> String? in
            guard let ref = line.split(separator: "\t").last, ref.hasPrefix("refs/tags/v") else { return nil }
            let version = String(ref.dropFirst("refs/tags/v".count))
            return parse(version) == nil ? nil : version
        }
        return versions.max { isNewer($1, than: $0) }
    }

    /// /usr/bin/git is a stub that offers to install the tools when they are
    /// missing, so check first instead of triggering that dialog.
    private static func developerToolsInstalled() -> Bool {
        run("/usr/bin/xcode-select", ["-p"]) != nil
    }

    /// Runs a command without any prompts and returns its output, or nil if it
    /// fails or takes longer than 20 seconds.
    private static func run(_ path: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GIT_ASKPASS"] = "/usr/bin/false"
        env["SSH_ASKPASS"] = "/usr/bin/false"
        env["GIT_SSH_COMMAND"] = "ssh -o BatchMode=yes -o ConnectTimeout=8"
        process.environment = env
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: timeout)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: Versions

    static func parse(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".").map { Int($0) }
        guard parts.count == 3, parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.compactMap { $0 }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        guard let x = parse(a), let y = parse(b) else { return false }
        return x.lexicographicallyPrecedes(y) == false && x != y
    }
}
