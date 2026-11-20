import AppKit
import SwiftUI

/// Checks whether the Claude Code side is set up: the hook script and every hook event.
final class HookCheck: ObservableObject {
    static let requiredEvents = [
        "UserPromptSubmit", "PostToolUse", "PermissionRequest", "Notification",
        "Stop", "StopFailure", "SessionEnd",
    ]

    @Published private(set) var scriptInstalled = false
    @Published private(set) var settingsFound = false
    @Published private(set) var missingEvents: [String] = []

    private let home = FileManager.default.homeDirectoryForCurrentUser

    func check() {
        let script = home.appendingPathComponent(".notchkeeper/hooks/notchkeeper-status.sh")
        scriptInstalled = FileManager.default.isExecutableFile(atPath: script.path)

        let settingsURL = home.appendingPathComponent(".claude/settings.json")
        guard
            let data = try? Data(contentsOf: settingsURL),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            settingsFound = false
            missingEvents = Self.requiredEvents
            return
        }
        settingsFound = true
        let hooks = json["hooks"] as? [String: Any] ?? [:]
        missingEvents = Self.requiredEvents.filter { event in
            let groups = hooks[event] as? [[String: Any]] ?? []
            return !groups.contains { group in
                let handlers = group["hooks"] as? [[String: Any]] ?? []
                return handlers.contains {
                    ($0["command"] as? String)?.contains("notchkeeper-status.sh") == true
                }
            }
        }
    }
}

final class SettingsWindowController {
    private let window: NSWindow
    private let hookCheck = HookCheck()

    init(store: StatusStore) {
        let view = SettingsView(settings: .shared, store: store, hooks: hookCheck)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 680),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Notchkeeper Settings"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.center()
    }

    func show() {
        hookCheck.check()
        AppSettings.shared.refreshLoginItem()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: StatusStore
    @ObservedObject var hooks: HookCheck

    var body: some View {
        Form {
            Section { header }

            Section("General") {
                Toggle("Open at login", isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { settings.setLaunchAtLogin($0) }
                ))
                if settings.loginItemNeedsApproval {
                    HStack {
                        Text("Waiting for your approval in System Settings.")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Login Items…") { settings.openLoginItemsSettings() }
                    }
                }
                Toggle("Expand the notch when a session needs you", isOn: $settings.autoExpand)
                Stepper(
                    "Keep it open for \(settings.autoExpandSeconds) seconds",
                    value: $settings.autoExpandSeconds, in: 2...15
                )
                .disabled(!settings.autoExpand)
            }

            Section {
                Toggle("Play sounds", isOn: $settings.soundsEnabled)
                soundPicker("Needs you", state: .needsYou, selection: $settings.needsYouSound)
                soundPicker("Failed", state: .error, selection: $settings.errorSound)
                soundPicker("Finished", state: .done, selection: $settings.doneSound)
            } header: {
                Text("Sounds")
            } footer: {
                Text("Choosing a sound plays it, even when sounds are off.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Stepper(
                    "Show up to \(settings.maxVisibleRows) sessions before scrolling",
                    value: $settings.maxVisibleRows, in: 2...8
                )
                Stepper(
                    "Mark as idle after \(settings.idleMinutes) min without activity",
                    value: $settings.idleMinutes, in: 1...60
                )
                HStack {
                    Button("Clear Finished") { store.clearFinished() }
                    Button("Clear All") { store.clearAll() }
                    Spacer()
                    Button("Open Status Folder") { NSWorkspace.shared.open(store.directory) }
                }
            } header: {
                Text("Sessions")
            } footer: {
                Text("Claude Code doesn't report when you interrupt it with Esc, so a working session that goes quiet turns grey. A single very long command can also look idle until it finishes.")
                    .foregroundStyle(.secondary)
            }

            Section("What the dot means") {
                legendRow(.needsYou, "Needs you", "Waiting for a permission or an answer")
                legendRow(.error, "Failed", "The turn stopped because of an API error")
                legendRow(.done, "Finished", "Your turn. Pulses while other sessions still work")
                legendRow(.working, "Working", "Claude is running")
                legendRow(.idle, "Idle", "No activity for a while, probably interrupted")
            }

            Section {
                checkRow(
                    ok: hooks.scriptInstalled,
                    okText: "Hook script installed",
                    problemText: "Hook script not found in ~/.notchkeeper/hooks"
                )
                checkRow(
                    ok: hooks.settingsFound && hooks.missingEvents.isEmpty,
                    okText: "All \(HookCheck.requiredEvents.count) hook events connected",
                    problemText: hooks.settingsFound
                        ? "Missing hooks: \(hooks.missingEvents.joined(separator: ", "))"
                        : "~/.claude/settings.json not found"
                )
                HStack {
                    Spacer()
                    Button("Check Again") { hooks.check() }
                }
            } header: {
                Text("Claude Code")
            } footer: {
                Text("To connect, merge hooks/settings-snippet.json from the Notchkeeper repo into ~/.claude/settings.json.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 680)
        .onChange(of: settings.needsYouSound) { _, new in settings.preview(new) }
        .onChange(of: settings.errorSound) { _, new in settings.preview(new) }
        .onChange(of: settings.doneSound) { _, new in settings.preview(new) }
    }

    private var header: some View {
        HStack(spacing: 14) {
            NotchBadge(state: store.sessions.first?.state)
            VStack(alignment: .leading, spacing: 2) {
                Text("Notchkeeper")
                    .font(.system(size: 17, weight: .semibold))
                Text(statusLine)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("Version \(version)")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }

    private var statusLine: String {
        let count = store.sessions.count
        if count == 0 { return "No sessions right now" }
        let waiting = store.sessions.filter { $0.state == .needsYou }.count
        let working = store.sessions.filter { $0.state == .working }.count
        var parts = ["\(count) session\(count == 1 ? "" : "s")"]
        if waiting > 0 { parts.append("\(waiting) waiting") }
        if working > 0 { parts.append("\(working) working") }
        return parts.joined(separator: " · ")
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    private func soundPicker(_ title: String, state: SessionState, selection: Binding<String>) -> some View {
        Picker(selection: selection) {
            ForEach(AppSettings.availableSounds, id: \.self) { Text($0).tag($0) }
        } label: {
            HStack(spacing: 8) {
                Circle().fill(state.color).frame(width: 8, height: 8)
                Text(title)
            }
        }
        .disabled(!settings.soundsEnabled)
    }

    private func legendRow(_ state: SessionState, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(state.color)
                .frame(width: 9, height: 9)
                .shadow(color: state == .needsYou ? state.color.opacity(0.8) : .clear, radius: 4)
            Text(title).frame(width: 74, alignment: .leading)
            Text(detail).foregroundStyle(.secondary)
        }
    }

    private func checkRow(ok: Bool, okText: String, problemText: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? NotchStyle.done : NotchStyle.needsYou)
            Text(ok ? okText : problemText)
        }
    }
}

/// A small drawing of the collapsed notch, used as the window's app badge.
private struct NotchBadge: View {
    let state: SessionState?

    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(white: 0.20), Color(white: 0.05)],
                    startPoint: .top, endPoint: .bottom
                ))
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            HStack(spacing: 0) {
                Spacer().frame(width: 10)
                UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4)
                    .fill(Color.black)
                    .frame(width: 26, height: 9)
                    .overlay(alignment: .trailing) {
                        Circle()
                            .fill(state?.color ?? Color(white: 0.35))
                            .frame(width: 4, height: 4)
                            .padding(.trailing, 3)
                    }
                Spacer()
            }
        }
        .frame(width: 44, height: 44)
    }
}
