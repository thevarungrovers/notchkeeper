import AppKit
import SwiftUI

// MARK: General

struct GeneralTab: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: StatusStore
    @ObservedObject var updater: UpdateChecker

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if case .available(let version) = updater.result, settings.checkForUpdates {
                updateBanner(version)
            }

            SettingsGroup {
                SwitchRow(title: "Open at login", isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { settings.setLaunchAtLogin($0) }
                ))
                if settings.loginItemNeedsApproval {
                    SettingsRow {
                        Text("Waiting for your approval in System Settings.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Login Items…") { settings.openLoginItemsSettings() }
                    }
                }
                RowDivider()
                SwitchRow(title: "Show icon in menu bar", isOn: $settings.showMenuBarIcon)
                if updater.isConfigured {
                    RowDivider()
                    SettingsRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Check for updates")
                            Text(updateStatusLine).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(updater.checking ? "Checking…" : "Check Now") { updater.check() }
                            .disabled(updater.checking || !settings.checkForUpdates)
                        Toggle("Check for updates", isOn: $settings.checkForUpdates)
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                }
            }

            HStack {
                Text("Keeps running in the background to watch your sessions.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Quit Notchkeeper") { NSApp.terminate(nil) }
            }
            .padding(.horizontal, 2)
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            NotchBadge(state: store.sessions.first?.state)
            VStack(alignment: .leading, spacing: 2) {
                Text("Notchkeeper").font(.system(size: 17, weight: .semibold))
                Text(statusLine).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Text("Version \(version)").font(.system(size: 11)).foregroundStyle(.secondary)
        }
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

    private func updateBanner(_ version: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("Version \(version) is available").font(.system(size: 13, weight: .semibold))
                Text("Run git pull and ./build.sh, then copy the app to Applications.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
            if let url = updater.latestTagURL {
                Button("What's New") { NSWorkspace.shared.open(url) }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.accentColor.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.accentColor.opacity(0.35)))
    }

    private var updateStatusLine: String {
        if !settings.checkForUpdates { return "Off" }
        if updater.checking { return "Checking…" }
        if updater.lastCheckFailed { return "Couldn't reach the repository. Will try again later." }
        switch updater.result {
        case .available(let version): return "Version \(version) is available"
        case .upToDate: return "Up to date"
        case nil: return "Not checked yet"
        }
    }
}

// MARK: Notch

struct NotchTab: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: StatusStore
    @ObservedObject var displays = Displays.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if DisplayRules.showsDisplayChoice(displays.screens) {
                showOn
            }
            if DisplayRules.showsPillSettings(choice: settings.displayChoice, screens: displays.screens) {
                pill
            }
            SettingsGroup(title: "Opening") {
                SwitchRow(title: "Open when a session needs you", isOn: $settings.autoExpand)
                RowDivider()
                StepperRow(title: "Keep it open for", value: "\(settings.autoExpandSeconds) s",
                           number: $settings.autoExpandSeconds, range: 2...15)
                    .disabled(!settings.autoExpand)
                RowDivider()
                StepperRow(title: "Sessions shown before scrolling", value: "\(settings.maxVisibleRows)",
                           number: $settings.maxVisibleRows, range: 2...8)
            }
        }
    }

    /// Shown only while more than one screen is connected.
    private var showOn: some View {
        let choices = DisplayRules.displayChoices(displays.screens)
        let shown = DisplayRules.shownChoice(settings.displayChoice, screens: displays.screens)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Show on").font(.system(size: 13, weight: .semibold)).padding(.horizontal, 2)
            HStack(spacing: 10) {
                if choices.contains(.builtInNotch) {
                    displayOption(.builtInNotch, "Built-in notch", detail: "Your Mac's notch",
                                  symbol: "laptopcomputer", selected: shown == .builtInNotch)
                }
                if choices.contains(.primary) {
                    displayOption(.primary, "Primary display", detail: "The menu bar's screen",
                                  symbol: "menubar.rectangle", selected: shown == .primary)
                }
                displayOption(.followMouse, "Follow the mouse", detail: "The pointer's screen",
                              symbol: "cursorarrow.motionlines", selected: shown == .followMouse)
            }
        }
    }

    /// One of the "Show on" boxes; clicking it selects it.
    private func displayOption(_ choice: DisplayChoice, _ title: String, detail: String,
                               symbol: String, selected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button {
            settings.displayChoice = choice
        } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .frame(height: 28)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 6)
            .background(shape.fill(selected ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor)))
            .overlay(shape.strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.12),
                                        lineWidth: selected ? 2 : 1))
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.accentColor)
                        .padding(6)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Shown only when the notch could end up on a screen without one.
    private var pill: some View {
        SettingsGroup(title: "Pill", detail: "· on screens without a notch") {
            PillPreview(width: settings.pillWidth,
                        height: settings.pillMatchesMenuBar ? 24 : settings.pillHeight,
                        hasSessions: !store.sessions.isEmpty)
                .padding(.top, 8)
            sliderRow("Closed width", value: $settings.pillWidth, range: AppSettings.pillWidthRange)
            RowDivider()
            SwitchRow(title: "Closed height matches the menu bar", isOn: $settings.pillMatchesMenuBar)
            if !settings.pillMatchesMenuBar {
                RowDivider()
                sliderRow("Closed height", value: $settings.pillHeight, range: AppSettings.pillHeightRange)
            }
            RowDivider()
            sliderRow("Opened width", value: $settings.pillOpenWidth, range: AppSettings.pillOpenWidthRange) {
                PillPreviewState.shared.openWhileDragging($0)
            }
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                           onEditingChanged: @escaping (Bool) -> Void = { _ in }) -> some View {
        SettingsRow {
            Text(title).frame(width: 110, alignment: .leading)
            // Rounded in the binding: a step would draw a tick for every point.
            Slider(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0.rounded() }),
                   in: range, onEditingChanged: onEditingChanged)
            Text("\(Int(value.wrappedValue)) pt")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .trailing)
        }
    }
}

// MARK: Alerts

struct AlertsTab: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var dnd = DoNotDisturb.shared

    /// Past this many ranges, the list scrolls instead of growing the window.
    private static let visibleRanges = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(title: "Do Not Disturb", info: (
                "dnd",
                "While it's on, Notchkeeper plays no sounds and doesn't open by itself, failures included. The dot still shows each session's state. Turning it off during quiet hours skips the rest of them."
            )) {
                dndStatus
                RowDivider()
                Text("Quiet hours")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                if dnd.schedule.count > Self.visibleRanges {
                    ScrollView { ranges }.frame(height: CGFloat(Self.visibleRanges) * 42)
                } else {
                    ranges
                }
                Button {
                    dnd.schedule.append(.evenings())
                } label: {
                    Label("Add Quiet Hours", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, 12)
                .padding(.top, 2)
                .padding(.bottom, 10)
            }

            SettingsGroup(title: "Sounds") {
                SwitchRow(title: "Play sounds", isOn: $settings.soundsEnabled)
                RowDivider()
                soundRow("Needs you", state: .needsYou, selection: $settings.needsYouSound)
                RowDivider()
                soundRow("Failed", state: .error, selection: $settings.errorSound)
                RowDivider()
                soundRow("Finished", state: .done, selection: $settings.doneSound)
            }
        }
        .onChange(of: settings.needsYouSound) { _, new in settings.preview(new) }
        .onChange(of: settings.errorSound) { _, new in settings.preview(new) }
        .onChange(of: settings.doneSound) { _, new in settings.preview(new) }
    }

    private var dndStatus: some View {
        SettingsRow {
            Image(systemName: dnd.isOn ? "moon.fill" : "moon")
                .foregroundStyle(dnd.isOn ? Color.indigo : Color.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(dnd.isOn ? "On" : "Off")
                if dnd.isOn {
                    Text(dnd.untilText).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if dnd.isOn {
                Button("Turn Off") { dnd.turnOff() }
            } else {
                Menu("Turn On") {
                    Button("For 1 Hour") { dnd.turnOn(until: Date().addingTimeInterval(60 * 60)) }
                    Button("Until \(DoNotDisturb.describe(DNDRules.nextMorning(after: Date())))") {
                        dnd.turnOn(until: DNDRules.nextMorning(after: Date()))
                    }
                    Button("Until I Turn It Off") { dnd.turnOn(until: DNDRules.indefinitely) }
                }
                .fixedSize()
            }
        }
    }

    private var ranges: some View {
        VStack(spacing: 0) {
            ForEach($dnd.schedule) { range in
                QuietHoursRow(range: range) {
                    dnd.schedule.removeAll { $0.id == range.wrappedValue.id }
                }
            }
        }
    }

    private func soundRow(_ title: String, state: SessionState, selection: Binding<String>) -> some View {
        SettingsRow {
            Circle().fill(state.color).frame(width: 8, height: 8)
            Text(title)
            Spacer()
            Picker(title, selection: selection) {
                ForEach(AppSettings.availableSounds, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .frame(width: 140)
            Button {
                settings.preview(selection.wrappedValue)
            } label: {
                Image(systemName: "play.fill")
            }
            .help("Play")
            .accessibilityLabel("Play \(title) sound")
        }
        .disabled(!settings.soundsEnabled)
    }
}

// MARK: Sessions

struct SessionsTab: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: StatusStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup {
                StepperRow(
                    title: "Mark as idle after",
                    subtitle: "A working session with no activity for this long turns grey.",
                    value: "\(settings.idleMinutes) min",
                    number: $settings.idleMinutes, range: 1...60
                )
                RowDivider()
                SettingsRow {
                    Button("Clear Finished Sessions") { store.clearFinished() }
                    Button("Clear All Sessions") { store.clearAll() }
                }
            }

            SettingsGroup(title: "What the dot means") {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading),
                                    GridItem(.flexible(), alignment: .topLeading)],
                          alignment: .leading, spacing: 12) {
                    legendItem(.needsYou, "Needs you", "Waiting for a permission or an answer")
                    legendItem(.error, "Failed", "Stopped on an API error")
                    legendItem(.done, "Finished", "Your turn")
                    legendItem(.working, "Working", "Claude is running")
                    legendItem(.idle, "Idle", "Quiet for a while, probably interrupted")
                }
                .padding(12)
            }
        }
    }

    private func legendItem(_ state: SessionState, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(state.color)
                .frame(width: 9, height: 9)
                .shadow(color: state == .needsYou ? state.color.opacity(0.8) : .clear, radius: 4)
                .padding(.top, 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: Agents

struct AgentsTab: View {
    let connectors: [AgentConnector]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(connectors.indices, id: \.self) { index in
                AgentCard(connector: connectors[index])
            }
            if let first = connectors.first { JQWarning(connector: first) }
        }
    }
}

/// One agent: its icon and name, whether it's connected, and the buttons.
private struct AgentCard: View {
    @ObservedObject var connector: AgentConnector

    private var integration: AgentConnector.Integration { connector.integration }

    var body: some View {
        SettingsGroup {
            SettingsRow {
                icon
                VStack(alignment: .leading, spacing: 2) {
                    Text(integration.name).font(.system(size: 13, weight: .semibold))
                    Text(statusDetail)
                        .font(.system(size: 12))
                        .foregroundStyle(statusColor)
                        .fixedSize(horizontal: false, vertical: true)
                    if let note {
                        Text(note)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                buttons
            }
            .padding(.vertical, 4)
            // Only failures are worth a line; the status above says the rest.
            if let result = connector.lastResult, !result.ok {
                RowDivider()
                Text(result.text)
                    .font(.system(size: 12))
                    .foregroundStyle(NotchStyle.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
        }
    }

    @ViewBuilder private var icon: some View {
        switch Agent.badge(integration.agent) {
        case .appIcon(let image):
            Image(nsImage: image).resizable().interpolation(.high).frame(width: 30, height: 30)
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
        case .label:
            Image(systemName: "terminal")
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
        }
    }

    @ViewBuilder private var buttons: some View {
        switch connector.status {
        case .notConnected:
            Button("Connect") { connector.connect() }.buttonStyle(.borderedProminent)
        case .needsUpdate:
            Button("Update") { connector.connect() }.buttonStyle(.borderedProminent)
            Button("Disconnect") { connector.disconnect() }
        case .connected:
            Button("Disconnect") { connector.disconnect() }
        case .unavailable:
            EmptyView()
        }
    }

    /// What each agent can't do, or needs from you.
    private var note: String? {
        switch integration.agent {
        case "codex": return "Codex runs new hooks only after you trust them with /hooks."
        case "cursor": return "Cursor doesn't say when it asks you, so a tool still going after 2 seconds counts as waiting, even a long command that needed no approval."
        default: return nil
        }
    }

    private var statusDetail: String {
        switch connector.status {
        case .connected: return "Connected"
        case .needsUpdate(let reason): return reason + ". Update to get the latest hooks."
        case .notConnected: return "Not connected"
        case .unavailable(let reason): return reason
        }
    }

    private var statusColor: Color {
        switch connector.status {
        case .connected: return NotchStyle.done
        case .needsUpdate, .unavailable: return NotchStyle.needsYou
        case .notConnected: return .secondary
        }
    }
}

private struct JQWarning: View {
    @ObservedObject var connector: AgentConnector

    var body: some View {
        if connector.jqMissing {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(NotchStyle.needsYou)
                Text("The hook script needs jq, which isn't installed. Install it with: brew install jq")
                    .font(.system(size: 12))
                    .textSelection(.enabled)
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(NotchStyle.needsYou.opacity(0.12)))
        }
    }
}
