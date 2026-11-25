import Foundation
import SwiftUI

/// Tweak sizes and colors here.
enum NotchStyle {
    static let earWidth: CGFloat = 34
    static let expandedWidth: CGFloat = 400
    static let rowHeight: CGFloat = 48
    static let listBottomPadding: CGFloat = 8
    /// The "+N more" strip under the list, there only when the list scrolls.
    static let moreHintHeight: CGFloat = 18
    static let cornerRadius: CGFloat = 10
    static let expandedCornerRadius: CGFloat = 18

    /// Opening and closing the notch. A spring settles the way the Dynamic Island does.
    static let morph = Animation.spring(response: 0.36, dampingFraction: 0.86)
    /// How long the morph takes to settle, before the window shrinks back.
    static let morphSettle: TimeInterval = 0.45

    static func expandedHeight(notchHeight: CGFloat, sessions: Int, maxRows: Int) -> CGFloat {
        notchHeight + CGFloat(min(max(sessions, 1), maxRows)) * rowHeight
            + (sessions > maxRows ? moreHintHeight : 0) + listBottomPadding
    }

    /// How many sessions are in each state, most urgent first, for the
    /// header's grid of counts. It has room for four: with five states at
    /// once, idle is left out, since its grey rows say it anyway.
    static func stateCounts(_ states: [SessionState]) -> [(state: SessionState, count: Int)] {
        let counts = [SessionState.needsYou, .error, .done, .working, .idle].compactMap { state in
            let count = states.filter { $0 == state }.count
            return count > 0 ? (state: state, count: count) : nil
        }
        return Array(counts.prefix(4))
    }

    /// The rows below the visible part of the list, scrolled `offset` points
    /// down. A row counts as hidden while less than half of it shows.
    static func hiddenRowsBelow(total: Int, visibleRows: Int, offset: CGFloat) -> Range<Int> {
        guard total > visibleRows else { return total..<total }
        let bottom = max(offset, 0) + CGFloat(visibleRows) * rowHeight
        let lastShown = Int((bottom / rowHeight - 0.5).rounded(.down))
        return min(max(lastShown + 1, visibleRows), total)..<total
    }

    static let needsYou = Color(red: 255 / 255, green: 176 / 255, blue: 32 / 255) // #FFB020
    static let error = Color(red: 255 / 255, green: 107 / 255, blue: 107 / 255)   // #FF6B6B
    static let done = Color(red: 77 / 255, green: 217 / 255, blue: 115 / 255)     // #4DD973
    static let working = Color(red: 115 / 255, green: 173 / 255, blue: 255 / 255) // #73ADFF
    static let idle = Color(red: 142 / 255, green: 147 / 255, blue: 156 / 255)    // #8E939C
}

extension SessionState {
    var color: Color {
        switch self {
        case .needsYou: return NotchStyle.needsYou
        case .error: return NotchStyle.error
        case .done: return NotchStyle.done
        case .working: return NotchStyle.working
        case .idle: return NotchStyle.idle
        }
    }

    var label: String {
        switch self {
        case .needsYou: return "waiting"
        case .error: return "failed"
        case .done: return "done"
        case .working: return "working"
        case .idle: return "idle"
        }
    }
}

struct NotchView: View {
    @ObservedObject var store: StatusStore
    @ObservedObject var ui: NotchUIState
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var dnd = DoNotDisturb.shared

    var body: some View {
        NotchMorph(progress: ui.expanded ? 1 : 0, parent: self)
            .animation(.easeOut(duration: 0.2), value: store.sessions.count)
    }

    /// The ear's dot, which sits in front of the physical notch when collapsed.
    /// A small moon beside it says Do Not Disturb is on, so a notch that stays
    /// quiet doesn't look broken.
    @ViewBuilder fileprivate var earDot: some View {
        if let top = store.sessions.first {
            HStack(spacing: 3) {
                if dnd.isOn {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 7, weight: .semibold))
                        .foregroundColor(.white.opacity(0.6))
                }
                StatusDot(state: top.state, pulsing: earPulses(top: top.state))
            }
            .frame(width: NotchStyle.earWidth)
        }
    }

    /// The header that replaces the ear when expanded.
    /// Each side keeps clear of the middle, where the camera housing covers
    /// the screen, so nothing ends up hidden behind it.
    fileprivate var header: some View {
        let side = max((ui.expandedWidth - ui.notchWidth) / 2 - 14 - 8, 40)
        return HStack(spacing: 0) {
            headerButtons
                .frame(width: side, alignment: .leading)
            Spacer(minLength: 0)
            StateCounts(counts: stateCounts)
                .frame(width: side, alignment: .trailing)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary)
        }
        .padding(.horizontal, 14)
        .frame(height: ui.notchHeight)
    }

    private var headerButtons: some View {
        HStack(spacing: 6) {
            // Mutes every session; the same switch as Play sounds in Settings.
            Button {
                settings.soundsEnabled.toggle()
            } label: {
                Image(systemName: settings.soundsEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white.opacity(settings.soundsEnabled ? 0.55 : 0.85))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(settings.soundsEnabled ? "Mute all sounds" : "Turn sounds back on")
            // Do Not Disturb: on until turned off, or off for the rest of the
            // current quiet hours. Timed options are in the menu bar and Settings.
            Button {
                dnd.toggle()
            } label: {
                Image(systemName: dnd.isOn ? "moon.fill" : "moon")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white.opacity(dnd.isOn ? 0.85 : 0.55))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(dnd.isOn ? "Do Not Disturb is on. \(dnd.untilText). Click to turn it off."
                           : "Turn on Do Not Disturb")
        }
    }

    /// Blue pulses when everything is working; green pulses when some sessions
    /// are done but others are still working. Amber and red always stay steady.
    private func earPulses(top: SessionState) -> Bool {
        switch top {
        case .working: return true
        case .done: return store.sessions.contains { $0.state == .working }
        case .needsYou, .error, .idle: return false
        }
    }

    private var stateCounts: [(state: SessionState, count: Int)] {
        NotchStyle.stateCounts(store.sessions.map(\.state))
    }

    private var summary: String {
        let parts = [SessionState.needsYou, .error, .working, .done, .idle].compactMap { state -> String? in
            let count = store.sessions.filter { $0.state == state }.count
            return count > 0 ? "\(count) \(state.label)" : nil
        }
        return parts.isEmpty ? "idle" : parts.joined(separator: ", ")
    }

    fileprivate var sessionList: some View {
        Group {
            if store.sessions.isEmpty {
                Text("No active sessions")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.5))
                    .frame(maxWidth: .infinity)
                    .frame(height: NotchStyle.rowHeight)
            } else {
                let maxRows = settings.maxVisibleRows
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        // Marked by agent only once more than one has sessions.
                        let showAgent = Set(store.sessions.map(\.agent)).count > 1
                        ForEach(store.sessions) { session in
                            SessionRow(session: session, store: store, ui: ui, showAgent: showAgent)
                        }
                    }
                    .background(GeometryReader { geometry in
                        let offset = -geometry.frame(in: .named(Self.listSpace)).minY
                        Color.clear
                            .onAppear { ui.listOffset = offset }
                            .onChange(of: offset) { _, new in ui.listOffset = new }
                    })
                }
                .coordinateSpace(name: Self.listSpace)
                .frame(height: CGFloat(min(store.sessions.count, maxRows)) * NotchStyle.rowHeight)
                if store.sessions.count > maxRows {
                    MoreHint(store: store, ui: ui, maxRows: maxRows)
                }
            }
        }
        .padding(.bottom, NotchStyle.listBottomPadding)
    }

    private static let listSpace = "sessionList"

    fileprivate var collapsedWidth: CGFloat {
        ui.notchWidth + (store.sessions.isEmpty ? 0 : NotchStyle.earWidth)
    }

    fileprivate var expandedHeight: CGFloat {
        NotchStyle.expandedHeight(notchHeight: ui.notchHeight, sessions: store.sessions.count,
                                  maxRows: settings.maxVisibleRows)
    }
}

/// Draws the notch at any point between collapsed (0) and expanded (1).
/// Size, corner radius, position and the content's fade all follow this one
/// animated value, and everything is clipped to the black shape, so nothing
/// shows outside it while it grows or shrinks.
struct NotchMorph: View, Animatable {
    var progress: CGFloat
    let parent: NotchView

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let p = progress
        let ui = parent.ui
        let hasEar = !parent.store.sessions.isEmpty
        let width = lerp(parent.collapsedWidth, ui.expandedWidth, p)
        let height = lerp(ui.notchHeight, parent.expandedHeight, p)
        let radius = lerp(NotchStyle.cornerRadius, NotchStyle.expandedCornerRadius, p)
        // The window stays centered on the notch; collapsed, the shape shifts
        // so its single ear sticks out on the right only.
        let offset = lerp(hasEar ? NotchStyle.earWidth / 2 : 0, 0, p)
        // The ear fades out early and the content fades in late, so they
        // never overlap and the content only shows once there's room for it.
        let earOpacity = clamp(1 - p / 0.35)
        let contentOpacity = clamp((p - 0.55) / 0.45)

        ZStack(alignment: .top) {
            HStack {
                Spacer()
                parent.earDot
            }
            .frame(width: width, height: ui.notchHeight)
            .opacity(earOpacity)

            VStack(spacing: 0) {
                parent.header
                parent.sessionList
            }
            .frame(width: ui.expandedWidth)
            .opacity(contentOpacity)
            .allowsHitTesting(p > 0.95)
        }
        .frame(width: width, height: height, alignment: .top)
        .background(Color.black)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius))
        .offset(x: offset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
    private func clamp(_ x: CGFloat) -> CGFloat { min(max(x, 0), 1) }
}

/// The opened header's counts: a number and a dot per state, two to a
/// row, most urgent first, so it never needs more room than the header has.
private struct StateCounts: View {
    let counts: [(state: SessionState, count: Int)]

    var body: some View {
        let rows = stride(from: 0, to: counts.count, by: 2).map { Array(counts[$0..<min($0 + 2, counts.count)]) }
        Grid(horizontalSpacing: 6, verticalSpacing: 1) {
            ForEach(rows.indices, id: \.self) { index in
                GridRow {
                    item(rows[index][0])
                    if rows[index].count > 1 {
                        Rectangle()
                            .fill(Color.white.opacity(0.2))
                            .frame(width: 1, height: 9)
                        item(rows[index][1])
                    }
                }
            }
        }
    }

    private func item(_ entry: (state: SessionState, count: Int)) -> some View {
        HStack(spacing: 4) {
            Text("\(entry.count)")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundColor(.white.opacity(0.75))
            Circle().fill(entry.state.color).frame(width: 6, height: 6)
        }
        .gridColumnAlignment(.trailing)
    }
}

/// "+N more" under a list that scrolls, counting the rows still below.
/// It turns amber when one of them is waiting for you, and fades out once
/// the last row is in view. It observes the scroll offset itself: the
/// notch's morph view doesn't redraw when only the offset changes.
private struct MoreHint: View {
    @ObservedObject var store: StatusStore
    @ObservedObject var ui: NotchUIState
    let maxRows: Int

    private var hidden: [Session] {
        Array(store.sessions[NotchStyle.hiddenRowsBelow(
            total: store.sessions.count, visibleRows: maxRows, offset: ui.listOffset
        )])
    }

    var body: some View {
        let hidden = hidden
        let waiting = hidden.filter { $0.state == .needsYou }.count
        let color = waiting > 0 ? NotchStyle.needsYou : Color.white.opacity(0.45)
        HStack(spacing: 8) {
            LinearGradient(colors: [color.opacity(0), color.opacity(0.4)], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1)
            Text(text(hidden: hidden.count, waiting: waiting))
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(color)
                .fixedSize()
            LinearGradient(colors: [color.opacity(0.4), color.opacity(0)], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1)
        }
        .padding(.horizontal, 24)
        .frame(height: NotchStyle.moreHintHeight)
        .opacity(hidden.isEmpty ? 0 : 1)
        .animation(.easeOut(duration: 0.15), value: hidden.count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hidden.isEmpty ? "" : text(hidden: hidden.count, waiting: waiting))
    }

    private func text(hidden: Int, waiting: Int) -> String {
        if waiting == 0 { return "+\(hidden) more" }
        if waiting == hidden { return "+\(waiting) needs you" }
        return "+\(hidden) more · \(waiting) needs you"
    }
}

/// Which agent a session belongs to: the icon of that agent's app when it's
/// installed on this Mac, else the agent's symbol, else its name.
private struct AgentBadge: View {
    let agent: String

    var body: some View {
        Group {
            switch Agent.badge(agent) {
            case .appIcon(let icon):
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 15, height: 15)
            case .symbol(let name):
                Image(systemName: name)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white.opacity(0.75))
                    .frame(width: 15, height: 15)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.14)))
            case .label(let name):
                Text(name)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.white.opacity(0.7))
                    .padding(.horizontal, 4)
                    .frame(height: 14)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.14)))
            }
        }
        .help(Agent.name(agent))
        .accessibilityLabel(Agent.name(agent))
    }
}

private struct SessionRow: View {
    let session: Session
    let store: StatusStore
    @ObservedObject var ui: NotchUIState
    let showAgent: Bool
    @ObservedObject private var settings = AppSettings.shared

    private var hovering: Bool { ui.hoveredSessionID == session.id }
    private var muted: Bool { settings.mutedSessions.contains(session.id) }

    var body: some View {
        HStack(spacing: 10) {
            StatusDot(state: session.state)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if showAgent { AgentBadge(agent: session.agent) }
                    Text(session.title.isEmpty ? session.project : session.title)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
                if let detail = detailLine {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.6))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if session.state == .working {
                TypingDots(color: session.state.color)
            }
            TimelineView(.periodic(from: .now, by: session.state == .working ? 1 : 30)) { context in
                Text(timeLabel(at: context.date))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundColor(.white.opacity(0.5))
                    .frame(minWidth: 26, alignment: .trailing)
            }
            // Sessions with no terminal are silent anyway, so they get no mute button.
            if !session.hasNoTerminal && (hovering || muted) {
                Button {
                    settings.toggleMute(session.id)
                } label: {
                    Image(systemName: muted ? "bell.slash.fill" : "bell.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white.opacity(muted ? 0.8 : 0.6))
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .help(muted ? "Unmute this session" : "Mute this session's sounds")
            }
            if session.state != .working {
                Button {
                    store.dismiss(session)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white.opacity(0.6))
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: NotchStyle.rowHeight)
        .background(hovering ? Color.white.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                ui.hoveredSessionID = session.id
            } else if ui.hoveredSessionID == session.id {
                ui.hoveredSessionID = nil
            }
        }
        .onTapGesture { TerminalActivator.focus(session, others: store.sessions) }
        .help(session.cwd)
    }

    /// Finished and working sessions have no status text; the green dot and
    /// the typing dots say it. Background runs (`claude -p` from a script)
    /// say so, since nobody can interrupt them with Esc.
    private var subtitle: String? {
        switch session.state {
        case .needsYou: return session.message.isEmpty ? "Waiting for you" : session.message
        case .error: return session.message.isEmpty ? "Stopped with an error" : session.message
        case .done, .working: return session.hasNoTerminal ? "Background run" : nil
        case .idle:
            return session.hasNoTerminal ? "Background run, no activity for a while"
                                         : "No activity, possibly interrupted"
        }
    }

    /// The second line: the project folder when the title is the first line, then the status.
    private var detailLine: String? {
        let parts = [session.title.isEmpty ? nil : session.project, subtitle].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func timeLabel(at date: Date) -> String {
        TimeLabel.text(for: session, at: date)
    }
}

enum TimeLabel {
    /// Working: how long the current turn has been running. Otherwise: how
    /// long ago the session last changed.
    static func text(for session: Session, at date: Date) -> String {
        if session.state == .working {
            return duration(Int(date.timeIntervalSince(session.started)))
        }
        return age(Int(date.timeIntervalSince(session.ts)))
    }

    static func duration(_ seconds: Int) -> String {
        let s = max(seconds, 0)
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        let minutes = (s % 3600) / 60
        return minutes == 0 ? "\(s / 3600)h" : "\(s / 3600)h \(minutes)m"
    }

    static func age(_ seconds: Int) -> String {
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        return "\(seconds / 3600)h"
    }
}

/// Three dots that brighten and lift one after another, like a typing indicator.
struct TypingDots: View {
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            TypingDotsFrame(color: color, time: context.date.timeIntervalSinceReferenceDate)
        }
    }
}

/// One frame of the typing dots at a given time.
struct TypingDotsFrame: View {
    let color: Color
    let time: TimeInterval

    static let period: TimeInterval = 1.2
    static let stagger = 0.18

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<3) { index in
                let wave = Self.wave(time: time, index: index)
                Circle()
                    .fill(color)
                    .frame(width: 4, height: 4)
                    .opacity(0.3 + 0.7 * wave)
                    .offset(y: -2 * wave)
            }
        }
        .frame(width: 20, height: 12)
    }

    /// 0 at rest, 1 at the top of the dot's bounce.
    static func wave(time: TimeInterval, index: Int) -> Double {
        let phase = time / period - Double(index) * stagger
        return max(0, sin(2 * .pi * phase))
    }
}

private struct StatusDot: View {
    let state: SessionState
    let pulsing: Bool

    init(state: SessionState, pulsing: Bool? = nil) {
        self.state = state
        self.pulsing = pulsing ?? (state == .working)
    }

    var body: some View {
        if pulsing {
            // Stateless pulse driven by the clock (the CLT toolchain cannot
            // expand SwiftUI's @State macro, so no @State-based animation).
            TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
                dot.opacity(pulseOpacity(at: context.date))
            }
        } else {
            dot
        }
    }

    private var dot: some View {
        Circle()
            .fill(state.color)
            .frame(width: 8, height: 8)
            .shadow(color: state == .needsYou ? state.color.opacity(0.9) : .clear, radius: 5)
    }

    private func pulseOpacity(at date: Date) -> Double {
        let phase = (sin(date.timeIntervalSinceReferenceDate * 2 * .pi / 1.8) + 1) / 2
        return 1.0 - 0.65 * phase
    }
}
