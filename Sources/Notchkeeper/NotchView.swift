import Foundation
import SwiftUI

/// Tweak sizes and colors here.
enum NotchStyle {
    static let earWidth: CGFloat = 34
    static let expandedWidth: CGFloat = 400
    static let rowHeight: CGFloat = 48
    static let listBottomPadding: CGFloat = 8
    static let cornerRadius: CGFloat = 10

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

    private var hasEar: Bool { !ui.expanded && !store.sessions.isEmpty }

    private var shapeWidth: CGFloat {
        ui.expanded
            ? NotchStyle.expandedWidth
            : ui.notchWidth + (hasEar ? NotchStyle.earWidth : 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            topBand
            if ui.expanded { sessionList }
        }
        .frame(width: shapeWidth)
        .background(
            UnevenRoundedRectangle(
                bottomLeadingRadius: NotchStyle.cornerRadius,
                bottomTrailingRadius: NotchStyle.cornerRadius
            )
            .fill(Color.black)
        )
        // The panel stays centered on the notch; shift the shape so the
        // single ear sticks out on the right only.
        .offset(x: hasEar ? NotchStyle.earWidth / 2 : 0)
        .animation(.easeOut(duration: 0.2), value: store.sessions)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// The band that sits in front of the physical notch: ears when collapsed,
    /// a header when expanded.
    private var topBand: some View {
        ZStack {
            if ui.expanded {
                HStack {
                    Text("Notchkeeper")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Text(summary)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.6))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .padding(.horizontal, 14)
                .transition(.opacity)
            } else if let top = store.sessions.first {
                HStack {
                    Spacer()
                    StatusDot(state: top.state, pulsing: earPulses(top: top.state))
                        .frame(width: NotchStyle.earWidth)
                }
                .transition(.opacity)
            }
        }
        .frame(height: ui.notchHeight)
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

    private var summary: String {
        let parts = [SessionState.needsYou, .error, .working, .done, .idle].compactMap { state -> String? in
            let count = store.sessions.filter { $0.state == state }.count
            return count > 0 ? "\(count) \(state.label)" : nil
        }
        return parts.isEmpty ? "idle" : parts.joined(separator: ", ")
    }

    private var sessionList: some View {
        Group {
            if store.sessions.isEmpty {
                Text("No active sessions")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.5))
                    .frame(maxWidth: .infinity)
                    .frame(height: NotchStyle.rowHeight)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(store.sessions) { session in
                            SessionRow(session: session, store: store, ui: ui)
                        }
                    }
                }
                .frame(
                    height: CGFloat(min(store.sessions.count, settings.maxVisibleRows))
                        * NotchStyle.rowHeight
                )
            }
        }
        .padding(.bottom, NotchStyle.listBottomPadding)
        .transition(.opacity)
    }
}

private struct SessionRow: View {
    let session: Session
    let store: StatusStore
    @ObservedObject var ui: NotchUIState

    private var hovering: Bool { ui.hoveredSessionID == session.id }

    var body: some View {
        HStack(spacing: 10) {
            StatusDot(state: session.state)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title.isEmpty ? session.project : session.title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                if let detail = detailLine {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.6))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if session.state == .working {
                Spinner(color: session.state.color)
            }
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(age(at: context.date))
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.5))
                    .frame(minWidth: 26, alignment: .trailing)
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
        .onTapGesture { TerminalActivator.activateFirstRunning() }
        .help(session.cwd)
    }

    /// Working sessions have no status text; the spinner shows it.
    private var subtitle: String? {
        switch session.state {
        case .needsYou: return session.message.isEmpty ? "Waiting for you" : session.message
        case .error: return session.message.isEmpty ? "Stopped with an error" : session.message
        case .done: return "Finished, your turn"
        case .working: return nil
        case .idle: return "No activity, possibly interrupted"
        }
    }

    /// The second line: the project folder when the title is the first line, then the status.
    private var detailLine: String? {
        let parts = [session.title.isEmpty ? nil : session.project, subtitle].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func age(at date: Date) -> String {
        let seconds = Int(date.timeIntervalSince(session.ts))
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        return "\(seconds / 3600)h"
    }
}

/// A small spinning arc, drawn here rather than with the system spinner,
/// which is dark grey and nearly invisible on the black panel.
private struct Spinner: View {
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .frame(width: 10, height: 10)
                .rotationEffect(.degrees(angle(at: context.date)))
        }
        .frame(width: 12, height: 12)
    }

    private func angle(at date: Date) -> Double {
        (date.timeIntervalSinceReferenceDate * 360).truncatingRemainder(dividingBy: 360)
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
