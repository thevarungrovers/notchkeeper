import AppKit
import Combine
import SwiftUI

/// What Settings is doing with the pill's size.
final class PillPreviewState: ObservableObject {
    static let shared = PillPreviewState()
    /// Settings is open on the Notch tab, where the pill's size is set.
    @Published var editing = false
    /// The opened width is being dragged, so the preview shows the pill open.
    @Published var showOpen = false
    private var pendingClose: DispatchWorkItem?

    /// Opens the preview while the opened width is dragged, and closes it a
    /// moment after it's let go, unless dragging starts again meanwhile.
    func openWhileDragging(_ dragging: Bool) {
        pendingClose?.cancel()
        pendingClose = nil
        if dragging {
            showOpen = true
            return
        }
        let close = DispatchWorkItem { [weak self] in self?.showOpen = false }
        pendingClose = close
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: close)
    }
}

/// While the pill's size is being changed in Settings, draws the pill on
/// every screen without a notch, so each change shows right away, even on a
/// screen the notch isn't on at the moment. Dragging the opened width opens it.
final class PillPreviewOverlay {
    private let state = PillPreviewState.shared
    private let settings = AppSettings.shared
    private let displays = Displays.shared
    private var panels: [UInt32: (panel: NSPanel, model: PillPreviewModel)] = [:]
    private var cancellables: Set<AnyCancellable> = []

    init() {
        Publishers.MergeMany(
            state.$editing.map { _ in () }.eraseToAnyPublisher(),
            state.$showOpen.map { _ in () }.eraseToAnyPublisher(),
            displays.$screens.map { _ in () }.eraseToAnyPublisher(),
            settings.$displayChoice.map { _ in () }.eraseToAnyPublisher(),
            settings.$pillWidth.map { _ in () }.eraseToAnyPublisher(),
            settings.$pillMatchesMenuBar.map { _ in () }.eraseToAnyPublisher(),
            settings.$pillHeight.map { _ in () }.eraseToAnyPublisher(),
            settings.$pillOpenWidth.map { _ in () }.eraseToAnyPublisher(),
            settings.$maxVisibleRows.map { _ in () }.eraseToAnyPublisher()
        )
        // @Published fires before the new value is stored; read it on the next turn.
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in self?.update() }
        .store(in: &cancellables)
    }

    private func update() {
        let screens = displays.screens
        let show = state.editing
            && DisplayRules.showsPillSettings(choice: settings.displayChoice, screens: screens)
        let targets = show ? screens.filter { !$0.hasNotch } : []

        for id in panels.keys where !targets.contains(where: { $0.id == id }) {
            panels[id]?.panel.orderOut(nil)
            panels[id] = nil
        }
        for screen in targets {
            let geometry = DisplayRules.geometry(
                on: screen,
                pillWidth: settings.pillWidth,
                pillHeight: settings.pillMatchesMenuBar ? nil : settings.pillHeight,
                pillOpenWidth: settings.pillOpenWidth,
                notchOpenWidth: NotchStyle.expandedWidth
            )
            let openHeight = NotchStyle.expandedHeight(
                notchHeight: geometry.closedHeight, sessions: settings.maxVisibleRows,
                maxRows: settings.maxVisibleRows
            )
            let entry = panels[screen.id] ?? makePanel(for: screen.id)
            // The window holds the largest shape; the shape morphs inside it.
            let width = max(geometry.openWidth, geometry.closedWidth)
            entry.panel.setFrame(NSRect(x: geometry.centerX - width / 2, y: geometry.top - openHeight,
                                        width: width, height: openHeight), display: true)
            entry.model.closed = CGSize(width: geometry.closedWidth, height: geometry.closedHeight)
            entry.model.opened = CGSize(width: geometry.openWidth, height: openHeight)
            if entry.model.open != state.showOpen {
                withAnimation(NotchStyle.morph) { entry.model.open = state.showOpen }
            }
            entry.panel.orderFrontRegardless()
        }
    }

    private func makePanel(for id: UInt32) -> (panel: NSPanel, model: PillPreviewModel) {
        let model = PillPreviewModel()
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        // Just under the real notch, which keeps its place if it's on this screen.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.sharingType = .none
        panel.contentView = NSHostingView(rootView: PillPreviewShape(model: model))
        panels[id] = (panel, model)
        return (panel, model)
    }
}

final class PillPreviewModel: ObservableObject {
    @Published var closed = CGSize(width: 160, height: 24)
    @Published var opened = CGSize(width: 400, height: 200)
    @Published var open = false
}

private struct PillPreviewShape: View {
    @ObservedObject var model: PillPreviewModel

    var body: some View {
        let size = model.open ? model.opened : model.closed
        let radius = model.open ? NotchStyle.expandedCornerRadius : NotchStyle.cornerRadius
        UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
            .fill(Color.black)
            .overlay {
                if model.open {
                    Text("\(Int(model.opened.width)) pt")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundColor(.white.opacity(0.5))
                }
            }
            .frame(width: size.width, height: size.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
