import AppKit
import Combine
import ServiceManagement

/// User preferences, saved to UserDefaults and edited in the Settings window.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var soundsEnabled: Bool { didSet { save(soundsEnabled, "soundsEnabled") } }
    @Published var needsYouSound: String { didSet { save(needsYouSound, "needsYouSound") } }
    @Published var doneSound: String { didSet { save(doneSound, "doneSound") } }
    @Published var errorSound: String { didSet { save(errorSound, "errorSound") } }

    @Published var autoExpand: Bool { didSet { save(autoExpand, "autoExpand") } }
    @Published var autoExpandSeconds: Int { didSet { save(autoExpandSeconds, "autoExpandSeconds") } }
    @Published var maxVisibleRows: Int { didSet { save(maxVisibleRows, "maxVisibleRows") } }
    @Published var idleMinutes: Int { didSet { save(idleMinutes, "idleMinutes") } }
    @Published var checkForUpdates: Bool { didSet { save(checkForUpdates, "checkForUpdates") } }
    @Published var showMenuBarIcon: Bool { didSet { save(showMenuBarIcon, "showMenuBarIcon") } }
    /// Which screen to use when more than one is connected.
    @Published var displayChoice: DisplayChoice { didSet { save(displayChoice.rawValue, "displayChoice") } }
    /// The pill shown on screens without a notch. Its opened height follows
    /// maxVisibleRows, like the notch.
    @Published var pillWidth: Double { didSet { save(pillWidth, "pillWidth") } }
    @Published var pillMatchesMenuBar: Bool { didSet { save(pillMatchesMenuBar, "pillMatchesMenuBar") } }
    @Published var pillHeight: Double { didSet { save(pillHeight, "pillHeight") } }
    @Published var pillOpenWidth: Double { didSet { save(pillOpenWidth, "pillOpenWidth") } }

    static let pillWidthRange: ClosedRange<Double> = 80...360
    static let pillHeightRange: ClosedRange<Double> = 18...40
    static let pillOpenWidthRange: ClosedRange<Double> = 320...600

    /// Sessions whose sounds are muted from their row, by session ID.
    @Published var mutedSessions: Set<String> {
        didSet { save(Array(mutedSessions).sorted(), "mutedSessions") }
    }

    func toggleMute(_ sessionID: String) {
        if mutedSessions.contains(sessionID) {
            mutedSessions.remove(sessionID)
        } else {
            mutedSessions.insert(sessionID)
        }
    }

    /// Mirrors the system's login item state; changing it registers or unregisters the app.
    @Published private(set) var launchAtLogin = false
    @Published private(set) var loginItemNeedsApproval = false

    /// "None" turns a single sound off.
    static let noSound = "None"

    /// System alert sounds, read from disk so the list matches this Mac.
    static let availableSounds: [String] = {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: "/System/Library/Sounds")) ?? []
        let names = files.map { ($0 as NSString).deletingPathExtension }.sorted()
        return [noSound] + names
    }()

    private let defaults = UserDefaults.standard

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: [
            "soundsEnabled": true,
            "needsYouSound": "Glass",
            "doneSound": "Tink",
            "errorSound": "Basso",
            "autoExpand": true,
            "autoExpandSeconds": 4,
            "maxVisibleRows": 4,
            "idleMinutes": 10,
            "checkForUpdates": true,
            "showMenuBarIcon": true,
            "displayChoice": DisplayChoice.builtInNotch.rawValue,
            "pillWidth": 160.0,
            "pillMatchesMenuBar": true,
            "pillHeight": 24.0,
            "pillOpenWidth": 400.0,
        ])
        soundsEnabled = d.bool(forKey: "soundsEnabled")
        needsYouSound = d.string(forKey: "needsYouSound") ?? "Glass"
        doneSound = d.string(forKey: "doneSound") ?? "Tink"
        errorSound = d.string(forKey: "errorSound") ?? "Basso"
        autoExpand = d.bool(forKey: "autoExpand")
        autoExpandSeconds = d.integer(forKey: "autoExpandSeconds")
        maxVisibleRows = d.integer(forKey: "maxVisibleRows")
        idleMinutes = d.integer(forKey: "idleMinutes")
        checkForUpdates = d.bool(forKey: "checkForUpdates")
        showMenuBarIcon = d.bool(forKey: "showMenuBarIcon")
        mutedSessions = Set(d.stringArray(forKey: "mutedSessions") ?? [])
        displayChoice = DisplayChoice(rawValue: d.string(forKey: "displayChoice") ?? "") ?? .builtInNotch
        pillWidth = d.double(forKey: "pillWidth").clamped(to: Self.pillWidthRange)
        pillMatchesMenuBar = d.bool(forKey: "pillMatchesMenuBar")
        pillHeight = d.double(forKey: "pillHeight").clamped(to: Self.pillHeightRange)
        pillOpenWidth = d.double(forKey: "pillOpenWidth").clamped(to: Self.pillOpenWidthRange)
        refreshLoginItem()
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }

    func play(_ sound: String) {
        guard soundsEnabled, sound != Self.noSound else { return }
        NSSound(named: sound)?.play()
    }

    /// Plays a sound even when sounds are off, for previewing a choice.
    func preview(_ sound: String) {
        guard sound != Self.noSound else { return }
        NSSound(named: sound)?.play()
    }

    // MARK: Login item

    func refreshLoginItem() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled || status == .requiresApproval
        loginItemNeedsApproval = status == .requiresApproval
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Notchkeeper: could not change login item: \(error.localizedDescription)")
        }
        refreshLoginItem()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
