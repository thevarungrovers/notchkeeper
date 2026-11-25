import AppKit
import Darwin

/// Works out where a session runs when its status file doesn't say, for
/// example a session that hasn't run a hook since Notchkeeper was updated.
enum TerminalLocator {
    struct ClaudeProcess: Equatable {
        let pid: Int32
        /// The device name without /dev/, such as "ttys003".
        let tty: String
        let arguments: String
        /// Which agent it runs: Claude Code, or Cursor's CLI.
        var agent = Agent.claudeCode
    }

    /// The terminal device of the Claude Code process running this session:
    /// the process started with the session's ID if there is one, otherwise
    /// the only process in the session's folder whose tab no other session
    /// owns. Returns a path like /dev/ttys003.
    static func tty(
        for session: Session,
        others: [Session],
        processes: [ClaudeProcess] = claudeProcesses(),
        directory: (Int32) -> String? = currentDirectory(of:)
    ) -> String? {
        if let exact = processes.first(where: { $0.arguments.contains(session.id) }) {
            return "/dev/" + exact.tty
        }

        let otherIDs = others.map(\.id).filter { $0 != session.id }
        var claimed = Set(others.filter { $0.id != session.id }.map(\.tty).filter { !$0.isEmpty })
        for process in processes where otherIDs.contains(where: { process.arguments.contains($0) }) {
            claimed.insert("/dev/" + process.tty)
        }

        let folder = standardized(session.cwd)
        guard !folder.isEmpty else { return nil }
        let matches = processes.filter {
            !claimed.contains("/dev/" + $0.tty) && directory($0.pid).map(standardized) == folder
        }
        return matches.count == 1 ? "/dev/" + matches[0].tty : nil
    }

    // MARK: Processes

    /// Running Claude Code processes. With `withTerminalOnly`, only those in a
    /// terminal tab; otherwise also background runs such as `claude -p`.
    static func claudeProcesses(withTerminalOnly: Bool = true,
                                agents: Set<String> = [Agent.claudeCode]) -> [ClaudeProcess] {
        guard let output = output("/bin/ps", ["-axww", "-o", "pid=,tty=,args="]) else { return [] }
        return parseProcessList(output, withTerminalOnly: withTerminalOnly, agents: agents)
    }

    /// Lines of `ps -o pid=,tty=,args=`, keeping the agents asked for: Claude
    /// Code's `claude`, and Cursor's CLI, which runs as `agent …/cursor-agent/…`.
    static func parseProcessList(_ text: String, withTerminalOnly: Bool = true,
                                 agents: Set<String> = [Agent.claudeCode]) -> [ClaudeProcess] {
        text.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard fields.count == 3, let pid = Int32(fields[0]) else { return nil }
            let tty = String(fields[1])
            let arguments = fields[2].trimmingCharacters(in: .whitespaces)
            let command = arguments.split(separator: " ").first.map(String.init) ?? ""
            let agent: String
            switch (command as NSString).lastPathComponent {
            case "claude": agent = Agent.claudeCode
            case "agent" where arguments.contains("cursor-agent"): agent = "cursor"
            default: return nil
            }
            guard agents.contains(agent) else { return nil }
            if withTerminalOnly, !(tty != "??" && tty.hasPrefix("tty")) { return nil }
            return ClaudeProcess(pid: pid, tty: tty, arguments: arguments, agent: agent)
        }
    }

    static func currentDirectory(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { raw in
            String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
        }
        return path.isEmpty ? nil : path
    }

    private static func standardized(_ path: String) -> String {
        path.isEmpty ? "" : (path as NSString).resolvingSymlinksInPath
    }

    // MARK: cmux

    /// The cmux workspace and pane showing a terminal device.
    static func cmuxPane(tty: String, cli: String) -> (workspace: String, surface: String)? {
        guard let output = output(cli, ["tree", "--all", "--id-format", "both"]) else { return nil }
        return parseCmuxTree(output, tty: tty)
    }

    /// Reads `cmux tree --all --id-format both`, whose lines look like
    /// "workspace workspace:2 <UUID> …" and "surface surface:28 <UUID> … tty=ttys009".
    static func parseCmuxTree(_ text: String, tty: String) -> (workspace: String, surface: String)? {
        let name = tty.hasPrefix("/dev/") ? String(tty.dropFirst(5)) : tty
        var workspace: String?
        for line in text.split(separator: "\n") {
            let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            if let i = words.firstIndex(where: { $0.hasPrefix("workspace:") }), i + 1 < words.count,
               words.indices.contains(i - 1), words[i - 1].hasSuffix("workspace") {
                workspace = words[i + 1]
            }
            if let i = words.firstIndex(where: { $0.hasPrefix("surface:") }), i + 1 < words.count,
               words.contains("tty=" + name), let workspace {
                return (workspace, words[i + 1])
            }
        }
        return nil
    }

    // MARK: Running commands

    static func output(_ path: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["CMUX_QUIET"] = "1"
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
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: timeout)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
