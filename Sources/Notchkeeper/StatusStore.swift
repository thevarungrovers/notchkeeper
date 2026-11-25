import AppKit
import Combine

enum SessionState: String, Codable {
    case needsYou = "needs_you"
    case error
    case done
    case working
    /// Not written by hooks: a working session with no activity for a while,
    /// usually because it was interrupted with Esc.
    case idle

    /// Lower sorts first.
    var urgency: Int {
        switch self {
        case .needsYou: return 0
        case .error: return 1
        case .done: return 2
        case .working: return 3
        case .idle: return 4
        }
    }
}

struct Session: Identifiable, Equatable {
    let id: String
    let state: SessionState
    let cwd: String
    let project: String
    /// The session's name in Claude Code (generated, or set with /rename). May be empty.
    let title: String
    let message: String
    /// The latest activity.
    let ts: Date
    /// When the current turn started (the prompt was sent).
    let started: Date
    /// Where the session runs, used to bring back its tab. Any may be empty.
    var terminalApp = ""
    var tty = ""
    var cmuxWorkspace = ""
    var cmuxSurface = ""
    /// The hook found no terminal for it, as with `claude -p` run from a
    /// script. Such sessions stay in the list but don't play sounds. Status
    /// from an older hook, which didn't look, counts as having a terminal.
    var hasNoTerminal = false
    /// Written by a hook that records the terminal (Notchkeeper 0.7 and later),
    /// so the session is known to be a Claude Code session.
    var fromCurrentHook = false
    /// When the status file last changed.
    var modified = Date.distantPast
    /// Which coding agent the session belongs to; see `Agent`.
    var agent = Agent.claudeCode
}

/// Watches the status directory where agent hooks drop one JSON file per session.
final class StatusStore: ObservableObject {
    @Published private(set) var sessions: [Session] = []

    /// Called when a session newly needs attention (waiting on you, or failed).
    var onAttention: (() -> Void)?
    /// Plays a sound by name; replaceable so tests can listen in.
    var playSound: (String) -> Void = { AppSettings.shared.play($0) }
    /// Whether a session's sounds are muted from its row; replaceable for tests.
    var isMuted: (String) -> Bool = { AppSettings.shared.mutedSessions.contains($0) }
    /// Whether Do Not Disturb is on: no sounds and no opening by itself.
    var isQuiet: () -> Bool = { DoNotDisturb.shared.isOn }

    /// Lists running Claude Code processes and reads their folders; replaceable for tests.
    var listClaudeProcesses: () -> [TerminalLocator.ClaudeProcess] = {
        TerminalLocator.claudeProcesses(withTerminalOnly: false, agents: StatusStore.checkedAgents)
    }
    /// Agents whose quit sessions can be found: Claude Code, and Cursor's CLI,
    /// which sends nothing when quit with Ctrl-C.
    static let checkedAgents: Set<String> = [Agent.claudeCode, "cursor"]
    var processDirectory: (Int32) -> String? = TerminalLocator.currentDirectory(of:)

    let directory: URL
    private let settings = AppSettings.shared
    private let maxAge: TimeInterval = 12 * 60 * 60
    private var timer: Timer?
    private var livenessTimer: Timer?
    private var knownStates: [String: SessionState]?
    /// How many checks in a row found no Claude Code process for a session.
    private var missedChecks: [String: Int] = [:]

    /// How often to look for sessions whose Claude Code has quit.
    static let livenessInterval: TimeInterval = 30
    /// A session is removed after this many checks in a row without its process...
    static let missedChecksBeforeRemoval = 2
    /// ...and only if its status file is at least this old, so a session that's
    /// just starting is never caught before its process shows up.
    static let minimumQuietTime: TimeInterval = 60
    /// Cursor tells when it's about to use a tool and when the tool is done,
    /// not when it asks you first. Such a "pending" wait counts only once the
    /// tool hasn't finished for this long, so quick allowed tools never show
    /// it; a long one that needed no approval does.
    static let pendingGrace: TimeInterval = 2

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".notchkeeper/status", isDirectory: true)) {
        self.directory = directory
    }

    func start() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        livenessTimer = Timer.scheduledTimer(withTimeInterval: Self.livenessInterval, repeats: true) { [weak self] _ in
            self?.checkForQuitSessions()
        }
    }

    // MARK: Sessions whose Claude Code has quit

    /// A session closed without a clean exit (terminal tab closed, process
    /// killed, Mac restarted) never sends SessionEnd, so its file would stay
    /// for 12 hours. Removes it once its Claude Code process is gone.
    private func checkForQuitSessions() {
        let list = listClaudeProcesses
        let folder = processDirectory
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let processes = list().map { ($0, folder($0.pid)) }
            DispatchQueue.main.async { self?.removeQuitSessions(processes: processes) }
        }
    }

    /// One liveness check against a list of running processes and their folders.
    func removeQuitSessions(processes: [(TerminalLocator.ClaudeProcess, String?)], now: Date = Date()) {
        let gone = Set(Self.sessionsWithoutProcess(sessions, processes: processes, now: now))
        missedChecks = missedChecks.filter { gone.contains($0.key) }
        var removed = false
        for id in gone {
            missedChecks[id, default: 0] += 1
            if missedChecks[id, default: 0] >= Self.missedChecksBeforeRemoval {
                try? FileManager.default.removeItem(at: fileURL(for: id))
                missedChecks[id] = nil
                removed = true
            }
        }
        if removed { refresh() }
    }

    /// Sessions that can be checked and have no running process of their
    /// agent: none started with the session's ID, none on the session's
    /// terminal (Cursor), and none in the session's folder.
    static func sessionsWithoutProcess(
        _ sessions: [Session],
        processes: [(TerminalLocator.ClaudeProcess, String?)],
        now: Date
    ) -> [String] {
        return sessions.filter { session in
            // A Cursor chat in the editor has no terminal, and no process of its own.
            guard session.fromCurrentHook, checkedAgents.contains(session.agent),
                  session.agent == Agent.claudeCode || !session.tty.isEmpty,
                  now.timeIntervalSince(session.modified) >= minimumQuietTime
            else {
                return false
            }
            let own = processes.filter { $0.0.agent == session.agent }
            if own.contains(where: { $0.0.arguments.contains(session.id) }) { return false }
            if !session.tty.isEmpty, own.contains(where: { "/dev/" + $0.0.tty == session.tty }) { return false }
            let folders = Set(own.compactMap { $0.1.map(standardized) })
            if !session.cwd.isEmpty, folders.contains(standardized(session.cwd)) { return false }
            return true
        }.map(\.id)
    }

    private static func standardized(_ path: String) -> String {
        (path as NSString).resolvingSymlinksInPath
    }

    func dismiss(_ session: Session) {
        try? FileManager.default.removeItem(at: fileURL(for: session.id))
        refresh()
    }

    func clearFinished() {
        for session in sessions where session.state != .working && session.state != .needsYou {
            try? FileManager.default.removeItem(at: fileURL(for: session.id))
        }
        refresh()
    }

    func clearAll() {
        for session in sessions {
            try? FileManager.default.removeItem(at: fileURL(for: session.id))
        }
        refresh()
    }

    private func fileURL(for id: String) -> URL {
        directory.appendingPathComponent(id + ".json")
    }

    private struct StatusFile: Decodable {
        var state: String
        var cwd: String?
        var project: String?
        var title: String?
        var message: String?
        var ts: Double?
        var started: Double?
        var terminal_app: String?
        var tty: String?
        var cmux_workspace: String?
        var cmux_surface: String?
        var agent: String?
        var pending: Bool?
    }

    func refresh() {
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        let now = Date()
        let idleAfter = TimeInterval(max(settings.idleMinutes, 1) * 60)

        var next: [Session] = []
        for url in urls where url.pathExtension == "json" {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? now
            if now.timeIntervalSince(modified) > maxAge {
                try? fm.removeItem(at: url) // dead session
                continue
            }
            guard
                let data = try? Data(contentsOf: url),
                let file = try? JSONDecoder().decode(StatusFile.self, from: data),
                var state = SessionState(rawValue: file.state),
                state != .idle
            else { continue }

            let ts = file.ts.map { Date(timeIntervalSince1970: $0) } ?? modified
            if state == .working && now.timeIntervalSince(ts) > idleAfter {
                state = .idle
            }
            // The file's own time is precise; ts is whole seconds.
            if state == .needsYou, file.pending == true, now.timeIntervalSince(modified) < Self.pendingGrace {
                state = .working
            }

            let cwd = file.cwd ?? ""
            let project = file.project.flatMap { $0.isEmpty ? nil : $0 }
                ?? (cwd as NSString).lastPathComponent
            next.append(Session(
                id: url.deletingPathExtension().lastPathComponent,
                state: state,
                cwd: cwd,
                project: project.isEmpty ? "session" : project,
                title: file.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                message: file.message ?? "",
                ts: ts,
                started: file.started.map { Date(timeIntervalSince1970: $0) } ?? ts,
                terminalApp: file.terminal_app ?? "",
                tty: file.tty ?? "",
                cmuxWorkspace: file.cmux_workspace ?? "",
                cmuxSurface: file.cmux_surface ?? "",
                hasNoTerminal: file.tty?.isEmpty ?? false,
                fromCurrentHook: file.tty != nil,
                modified: modified,
                agent: Agent.id(from: file.agent)
            ))
        }

        next.sort {
            $0.state.urgency != $1.state.urgency
                ? $0.state.urgency < $1.state.urgency
                : $0.ts > $1.ts
        }

        if next != sessions { sessions = next }
        notifyTransitions(to: next)
    }

    private func notifyTransitions(to next: [Session]) {
        var newStates: [String: SessionState] = [:]
        for session in next { newStates[session.id] = session.state }
        defer { knownStates = newStates }

        // First refresh after launch: adopt what is on disk without ringing.
        guard let known = knownStates else { return }
        // The dot still changes; only the sound and the opening are held back.
        if isQuiet() { return }

        var attention = false
        var needsYou = false
        var failed = false
        var done = false
        for session in next where known[session.id] != session.state {
            let audible = !session.hasNoTerminal && !isMuted(session.id)
            switch session.state {
            case .needsYou:
                attention = true
                needsYou = needsYou || audible
            case .error:
                attention = true
                failed = failed || audible
            case .done:
                if known[session.id] != nil { done = done || audible }
            case .working, .idle:
                break
            }
        }

        if needsYou {
            playSound(settings.needsYouSound)
        } else if failed {
            playSound(settings.errorSound)
        } else if done {
            playSound(settings.doneSound)
        }
        if attention { onAttention?() }
    }
}
