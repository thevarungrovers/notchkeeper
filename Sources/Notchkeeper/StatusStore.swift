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
}

/// Watches the status directory where agent hooks drop one JSON file per session.
final class StatusStore: ObservableObject {
    @Published private(set) var sessions: [Session] = []

    /// Called when a session newly needs attention (waiting on you, or failed).
    var onAttention: (() -> Void)?
    /// Plays a sound by name; replaceable so tests can listen in.
    var playSound: (String) -> Void = { AppSettings.shared.play($0) }

    let directory: URL
    private let settings = AppSettings.shared
    private let maxAge: TimeInterval = 12 * 60 * 60
    private var timer: Timer?
    private var knownStates: [String: SessionState]?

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
                hasNoTerminal: file.tty?.isEmpty ?? false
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

        var attention = false
        var needsYou = false
        var failed = false
        var done = false
        for session in next where known[session.id] != session.state {
            let audible = !session.hasNoTerminal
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
