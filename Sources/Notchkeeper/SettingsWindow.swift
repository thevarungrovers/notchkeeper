import AppKit
import SwiftUI

final class SettingsWindowController {
    private let window: NSWindow
    private let connector = ClaudeCodeConnector()

    init(store: StatusStore, updater: UpdateChecker) {
        let view = SettingsView(settings: .shared, store: store, connector: connector, updater: updater)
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
        connector.check()
        AppSettings.shared.refreshLoginItem()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: StatusStore
    @ObservedObject var connector: ClaudeCodeConnector
    @ObservedObject var updater: UpdateChecker

    var body: some View {
        Form {
            Section {
                header
                if case .available(let version) = updater.result, settings.checkForUpdates {
                    updateBanner(version)
                }
            }

            claudeCodeSection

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
                Toggle(isOn: $settings.showMenuBarIcon) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show icon in menu bar")
                        if !settings.showMenuBarIcon {
                            Text("To get back to Settings, open Notchkeeper from Finder or Spotlight.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Toggle("Expand the notch when a session needs you", isOn: $settings.autoExpand)
                Stepper(
                    "Keep it open for \(settings.autoExpandSeconds) seconds",
                    value: $settings.autoExpandSeconds, in: 2...15
                )
                .disabled(!settings.autoExpand)
                if updater.isConfigured {
                    Toggle(isOn: $settings.checkForUpdates) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Check for updates")
                            Text(updateStatusLine)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Spacer()
                        Button(updater.checking ? "Checking…" : "Check Now") { updater.check() }
                            .disabled(updater.checking)
                    }
                }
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
                HStack {
                    Text("Notchkeeper keeps running in the background to watch your sessions.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Quit Notchkeeper") { NSApp.terminate(nil) }
                }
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

    private func updateBanner(_ version: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(NotchStyle.working)
            VStack(alignment: .leading, spacing: 4) {
                Text("Version \(version) is available")
                    .font(.system(size: 13, weight: .semibold))
                Text("You have \(updater.currentVersion). To update, run git pull and ./build.sh in your Notchkeeper folder, then copy build/Notchkeeper.app to Applications.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer()
            if let url = updater.latestTagURL {
                Button("What's New") { NSWorkspace.shared.open(url) }
            }
        }
        .padding(.vertical, 2)
    }

    private var updateStatusLine: String {
        if updater.checking { return "Checking…" }
        if updater.lastCheckFailed { return "Couldn't reach the repository. Will try again later." }
        switch updater.result {
        case .available(let version): return "Version \(version) is available."
        case .upToDate: return "Up to date."
        case nil: return "Not checked yet."
        }
    }

    private var claudeCodeSection: some View {
        Section {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: statusIcon.name)
                    .font(.system(size: 18))
                    .foregroundStyle(statusIcon.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle).font(.system(size: 13, weight: .semibold))
                    Text(statusDetail)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(.vertical, 2)

            if connector.jqMissing {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(NotchStyle.needsYou)
                    Text("The hook script needs jq, which isn't installed. Install it with: brew install jq")
                        .font(.system(size: 12))
                        .textSelection(.enabled)
                }
            }

            HStack {
                switch connector.status {
                case .notConnected:
                    Button("Connect Claude Code") { connector.connect() }
                        .buttonStyle(.borderedProminent)
                case .needsUpdate:
                    Button("Update Connection") { connector.connect() }
                        .buttonStyle(.borderedProminent)
                    Button("Disconnect") { connector.disconnect() }
                case .connected:
                    Button("Disconnect") { connector.disconnect() }
                case .unavailable:
                    EmptyView()
                }
                Spacer()
                Button("Check Again") { connector.check() }
            }

            if let result = connector.lastResult {
                Text(result.text)
                    .font(.system(size: 12))
                    .foregroundStyle(result.ok ? Color.secondary : NotchStyle.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        } header: {
            Text("Claude Code")
        } footer: {
            Text("Connecting installs the hook script in ~/.notchkeeper/hooks and adds Notchkeeper's hooks to ~/.claude/settings.json. Your other hooks and settings stay as they are, and the file is backed up first.")
                .foregroundStyle(.secondary)
        }
    }

    private var statusIcon: (name: String, color: Color) {
        switch connector.status {
        case .connected: return ("checkmark.circle.fill", NotchStyle.done)
        case .needsUpdate: return ("arrow.triangle.2.circlepath.circle.fill", NotchStyle.needsYou)
        case .notConnected: return ("circle.dashed", Color.secondary)
        case .unavailable: return ("exclamationmark.triangle.fill", NotchStyle.needsYou)
        }
    }

    private var statusTitle: String {
        switch connector.status {
        case .connected: return "Connected"
        case .needsUpdate: return "Needs an update"
        case .notConnected: return "Not connected"
        case .unavailable: return "Can't connect from here"
        }
    }

    private var statusDetail: String {
        switch connector.status {
        case .connected:
            return "All \(connector.requiredEvents.count) hooks are in place. New Claude Code sessions report here."
        case .needsUpdate(let reason):
            return reason + ". Update to get the latest hooks."
        case .notConnected:
            return "Claude Code sessions won't appear until you connect."
        case .unavailable(let reason):
            return reason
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
