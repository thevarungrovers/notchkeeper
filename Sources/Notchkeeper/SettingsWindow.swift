import AppKit
import SwiftUI

final class SettingsWindowController {
    private let window: NSWindow
    private let tabs: SettingsTabController
    private let connectors: [AgentConnector]

    init(store: StatusStore, updater: UpdateChecker) {
        let connectors = AgentConnector.Integration.all.map { AgentConnector($0) }
        let tabs = SettingsTabController()
        tabs.tabStyle = .toolbar
        Self.add("General", symbol: "gearshape", to: tabs,
                 GeneralTab(settings: .shared, store: store, updater: updater))
        Self.add("Notch", symbol: "macbook", to: tabs, NotchTab(settings: .shared, store: store))
        Self.add("Alerts", symbol: "bell", to: tabs, AlertsTab(settings: .shared))
        Self.add("Sessions", symbol: "list.bullet", to: tabs, SessionsTab(settings: .shared, store: store))
        Self.add("Agents", symbol: "terminal", to: tabs, AgentsTab(connectors: connectors))
        window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        self.tabs = tabs
        self.connectors = connectors

        tabs.onSelect = { [weak self] index in
            if index == SettingsTabController.agentsIndex { connectors.forEach { $0.check() } }
            self?.updatePillPreview()
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            self?.updatePillPreview(closing: true)
        }
        for name in [NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                self?.updatePillPreview()
            }
        }
    }

    /// The pill is previewed on every screen while its size can be changed:
    /// Settings open, on the Notch tab.
    private func updatePillPreview(closing: Bool = false) {
        let editing = !closing && window.isVisible && !window.isMiniaturized
            && tabs.selectedTabViewItemIndex == SettingsTabController.notchIndex
        let state = PillPreviewState.shared
        if state.editing != editing { state.editing = editing }
        if !editing { state.showOpen = false }
    }

    private static func add<Content: View>(_ title: String, symbol: String, to tabs: SettingsTabController,
                                           _ content: Content) {
        let index = tabs.tabViewItems.count
        // The window follows each tab's height, so tabs never scroll. The
        // content measures itself: the hosting controller's preferred size
        // only caught up with a shrinking tab after the next click.
        let host = NSHostingController(rootView: content
            .padding(20)
            .frame(width: SettingsLayout.width, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { geometry in
                Color.clear
                    .onAppear { [weak tabs] in tabs?.contentSizeChanged(geometry.size, at: index) }
                    .onChange(of: geometry.size) { [weak tabs] _, size in
                        tabs?.contentSizeChanged(size, at: index)
                    }
            })
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top))
        host.sizingOptions = []
        host.title = title
        let item = NSTabViewItem(viewController: host)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        tabs.addTabViewItem(item)
    }

    func show() {
        connectors.forEach { $0.check() }
        AppSettings.shared.refreshLoginItem()
        // Until an agent is connected, there's nothing to show anywhere else.
        if connectors.allSatisfy({ $0.status == .notConnected }) {
            tabs.selectedTabViewItemIndex = SettingsTabController.agentsIndex
        }
        tabs.fitWindow(animated: false)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        updatePillPreview()
    }
}

/// Toolbar tabs, like the settings of Safari or Mail: the window takes the
/// height of the selected tab, and follows it when that tab grows or shrinks.
final class SettingsTabController: NSTabViewController {
    static let notchIndex = 1
    static let agentsIndex = 4
    var onSelect: ((Int) -> Void)?
    /// Each tab's content size, as it last measured itself.
    private var contentSizes: [Int: CGSize] = [:]

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        fitWindow(animated: true)
        onSelect?(selectedTabViewItemIndex)
    }

    func contentSizeChanged(_ size: CGSize, at index: Int) {
        guard contentSizes[index] != size else { return }
        contentSizes[index] = size
        if index == selectedTabViewItemIndex { fitWindow(animated: true) }
    }

    /// Resizes the window to the selected tab, keeping its top edge in place.
    func fitWindow(animated: Bool) {
        guard let window = view.window, let size = contentSizes[selectedTabViewItemIndex],
              size.width > 0, size.height > 0
        else { return }
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        guard frame != window.frame else { return }
        window.setFrame(frame, display: true, animate: animated && window.isVisible)
    }
}

enum SettingsLayout {
    static let width: CGFloat = 560
}

/// Which explanation popover is open, if any.
final class SettingsUIState: ObservableObject {
    static let shared = SettingsUIState()
    @Published var openInfo: String?
}

/// A titled box of rows, like a grouped form section.
struct SettingsGroup<Content: View>: View {
    var title: String?
    var detail: String?
    var info: (id: String, text: String)?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    if let detail {
                        Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    if let info { InfoButton(id: info.id, text: info.text) }
                }
                .padding(.horizontal, 2)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08)))
        }
    }
}

/// One row inside a `SettingsGroup`.
struct SettingsRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 10) { content }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
    }
}

/// The line between two rows of a group.
struct RowDivider: View {
    var body: some View { Divider().padding(.leading, 12) }
}

/// A title, an optional line under it, and a switch on the right.
struct SwitchRow: View {
    let title: String
    var subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

/// A title, the current value and a stepper on the right.
struct StepperRow: View {
    let title: String
    var subtitle: String?
    let value: String
    @Binding var number: Int
    let range: ClosedRange<Int>

    var body: some View {
        SettingsRow {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(value).monospacedDigit()
            Stepper(title, value: $number, in: range).labelsHidden()
        }
    }
}

/// A small ⓘ that shows a longer explanation in a popover.
struct InfoButton: View {
    let id: String
    let text: String
    @ObservedObject var ui = SettingsUIState.shared

    var body: some View {
        Button {
            ui.openInfo = ui.openInfo == id ? nil : id
        } label: {
            Image(systemName: "info.circle").foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("More about this")
        .popover(isPresented: Binding(
            get: { ui.openInfo == id },
            set: { if !$0, ui.openInfo == id { ui.openInfo = nil } }
        ), arrowEdge: .bottom) {
            Text(text)
                .font(.system(size: 12))
                .frame(width: 280, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
        }
    }
}

/// A small drawing of the collapsed notch, used as the window's app badge.
struct NotchBadge: View {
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
struct QuietHoursRow: View {
    @Binding var range: QuietHours
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 4) {
                ForEach(Self.orderedWeekdays, id: \.self) { day in
                    dayButton(day)
                }
            }
            HStack(spacing: 6) {
                DatePicker("From", selection: time(\.start), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                Text("to").foregroundStyle(.secondary)
                DatePicker("To", selection: time(\.end), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                if range.crossesMidnight {
                    Text("next day")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Button(action: onRemove) {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Remove these quiet hours")
            .accessibilityLabel("Remove these quiet hours")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
        .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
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
struct PillPreview: View {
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
