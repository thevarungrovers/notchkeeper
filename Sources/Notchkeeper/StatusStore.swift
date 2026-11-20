import AppKit
import Combine

/// Notification sounds. Set `enabled` to false to silence everything,
/// or swap the names for any system sound in /System/Library/Sounds.
enum Sounds {
    static let enabled = true
    static let needsYou = "Glass"
    static let done = "Tink"
}

enum SessionState: String, Codable {
    case needsYou = "needs_you"
    case done
    case working

    /// Lower sorts first.
    var urgency: Int {
        switch self {
        case .needsYou: return 0
        case .done: return 1
        case .working: return 2
        }
    }
}

struct Session: Identifiable, Equatable {
    let id: String
    let state: SessionState
    let cwd: String
    let project: String
    let message: String
    let ts: Date
}

/// Watches the status directory where agent hooks drop one JSON file per session.
final class StatusStore: ObservableObject {
    @Published private(set) var sessions: [Session] = []

    /// Called when a session newly enters the needs_you state.
    var onNeedsYou: (() -> Void)?

    private let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".notchkeeper/status", isDirectory: true)
    private let maxAge: TimeInterval = 12 * 60 * 60
    private var timer: Timer?
    private var knownStates: [String: SessionState]?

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
        for session in sessions where session.state == .done {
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
        var message: String?
        var ts: Double?
    }

    private func refresh() {
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []

        var next: [Session] = []
        for url in urls where url.pathExtension == "json" {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? Date()
            if Date().timeIntervalSince(modified) > maxAge {
                try? fm.removeItem(at: url) // dead session
                continue
            }
            guard
                let data = try? Data(contentsOf: url),
                let file = try? JSONDecoder().decode(StatusFile.self, from: data),
                let state = SessionState(rawValue: file.state)
            else { continue }

            let cwd = file.cwd ?? ""
            let project = file.project.flatMap { $0.isEmpty ? nil : $0 }
                ?? (cwd as NSString).lastPathComponent
            next.append(Session(
                id: url.deletingPathExtension().lastPathComponent,
                state: state,
                cwd: cwd,
                project: project.isEmpty ? "session" : project,
                message: file.message ?? "",
                ts: file.ts.map { Date(timeIntervalSince1970: $0) } ?? modified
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

        var needsYou = false
        var done = false
        for session in next where known[session.id] != session.state {
            if session.state == .needsYou { needsYou = true }
            if session.state == .done && known[session.id] != nil { done = true }
        }
        if needsYou {
            play(Sounds.needsYou)
            onNeedsYou?()
        } else if done {
            play(Sounds.done)
        }
    }

    private func play(_ name: String) {
        guard Sounds.enabled else { return }
        NSSound(named: name)?.play()
    }
}
