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
    @ObservedObject var displays = Displays.shared
    @ObservedObject var dnd = DoNotDisturb.shared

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

            if DisplayRules.showsDisplayChoice(displays.screens) {
                showOnSection
            }

            if DisplayRules.showsPillSettings(choice: settings.displayChoice, screens: displays.screens) {
                pillSection
            }

            dndSection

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
        .onChange(of: settings.doneSound) { _, new in settings.preview(new) }    }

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

    // MARK: Do Not Disturb

    private var dndSection: some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: dnd.isOn ? "moon.fill" : "moon")
                    .font(.system(size: 15))
                    .foregroundStyle(dnd.isOn ? Color.indigo : Color.secondary)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(dnd.isOn ? "On" : "Off")
                    if dnd.isOn {
                        Text(dnd.untilText)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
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

            ForEach($dnd.schedule) { range in
                QuietHoursRow(range: range) {
                    dnd.schedule.removeAll { $0.id == range.wrappedValue.id }
                }
            }

            HStack {
                Spacer()
                Button("Add Quiet Hours") { dnd.schedule.append(.evenings()) }
            }
        } header: {
            Text("Do Not Disturb")
        } footer: {
            Text("While it's on, Notchkeeper plays no sounds and doesn't open by itself; the dot still shows each session's state. Quiet hours turn it on at set times. Turning it off during quiet hours skips the rest of them.")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Screens

    /// Shown only while more than one screen is connected.
    private var showOnSection: some View {
        let choices = DisplayRules.displayChoices(displays.screens)
        let shown = DisplayRules.shownChoice(settings.displayChoice, screens: displays.screens)
        return Section("Show on") {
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
            .padding(.vertical, 2)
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
            .background(shape.fill(selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04)))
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
    private var pillSection: some View {
        Section {
            PillPreview(width: settings.pillWidth,
                        height: settings.pillMatchesMenuBar ? 24 : settings.pillHeight,
                        hasSessions: !store.sessions.isEmpty)
            sliderRow("Closed width", value: $settings.pillWidth, range: AppSettings.pillWidthRange)
            Toggle("Closed height matches the menu bar", isOn: $settings.pillMatchesMenuBar)
            if !settings.pillMatchesMenuBar {
                sliderRow("Closed height", value: $settings.pillHeight, range: AppSettings.pillHeightRange)
            }
            sliderRow("Opened width", value: $settings.pillOpenWidth, range: AppSettings.pillOpenWidthRange)
        } header: {
            Text("Pill")
        } footer: {
            Text("Used on screens without a notch. The opened height follows \"Show up to \(settings.maxVisibleRows) sessions before scrolling\" below.")
                .foregroundStyle(.secondary)
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title)
            // Rounded in the binding: a step would draw a tick for every point.
            Slider(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0.rounded() }),
                   in: range)
            Text("\(Int(value.wrappedValue)) pt")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .trailing)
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

/// One quiet-hours range: the days it starts on, and its times.
private struct QuietHoursRow: View {
    @Binding var range: QuietHours
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(Self.orderedWeekdays, id: \.self) { day in
                    dayButton(day)
                }
                Spacer()
                Button(action: onRemove) {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove these quiet hours")
            }
            HStack(spacing: 6) {
                Text("From")
                DatePicker("From", selection: time(\.start), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                Text("to")
                DatePicker("To", selection: time(\.end), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                if range.crossesMidnight {
                    Text("next day")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .padding(.vertical, 2)
    }

    private func dayButton(_ day: Int) -> some View {
        let on = range.days.contains(day)
        let letter = Calendar.current.veryShortWeekdaySymbols[day - 1]
        return Button {
            if on { range.days.remove(day) } else { range.days.insert(day) }
        } label: {
            Text(letter)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 22)
                .foregroundStyle(on ? Color.white : Color.primary)
                .background(Circle().fill(on ? Color.accentColor : Color.primary.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(Calendar.current.weekdaySymbols[day - 1])
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Weekdays starting from this Mac's first day of the week.
    private static var orderedWeekdays: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    /// Minutes after midnight, shown in a time picker.
    private func time(_ key: WritableKeyPath<QuietHours, Int>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(byAdding: .minute, value: range[keyPath: key],
                                      to: Calendar.current.startOfDay(for: Date())) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                range[keyPath: key] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }
}

/// The closed pill at its real size, on a strip standing in for the menu bar.
private struct PillPreview: View {
    let width: Double
    let height: Double
    let hasSessions: Bool

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(Color(white: 0.5).opacity(0.25))
                .frame(height: 24)
            HStack(spacing: 0) {
                Spacer().frame(width: CGFloat(width))
                if hasSessions {
                    Circle().fill(NotchStyle.needsYou).frame(width: 8, height: 8)
                        .frame(width: NotchStyle.earWidth)
                }
            }
            .frame(height: CGFloat(height))
            .background(
                UnevenRoundedRectangle(bottomLeadingRadius: NotchStyle.cornerRadius,
                                       bottomTrailingRadius: NotchStyle.cornerRadius)
                    .fill(Color.black)
            )
            .offset(x: hasSessions ? NotchStyle.earWidth / 2 : 0)
        }
        .frame(maxWidth: .infinity)
        .frame(height: CGFloat(max(height, 24)) + 6, alignment: .top)
        .clipped()
    }
}
