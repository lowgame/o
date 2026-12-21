import AppKit
import Observation
import ServiceManagement

/// Uygulama geneli tercihler (tek tema, panel sabitleme, başlangıçta açılma, writo tercihleri).
@MainActor
@Observable
final class Settings {
    static let shared = Settings()

    @ObservationIgnored private let defaults = UserDefaults.standard

    var theme: ThemeMode {
        didSet {
            defaults.set(theme.rawValue, forKey: Keys.theme)
            applyTheme()
        }
    }

    var isPinned: Bool {
        didSet { defaults.set(isPinned, forKey: Keys.pinned) }
    }

    var typewriter: Bool {
        didSet { defaults.set(typewriter, forKey: Keys.typewriter) }
    }

    var typewriterUses: Int {
        didSet { defaults.set(typewriterUses, forKey: Keys.typewriterUses) }
    }

    private(set) var launchAtLogin: Bool

    private enum Keys {
        static let theme = "o.theme"
        static let pinned = "o.pinned"
        static let typewriter = "writo.typewriter"
        static let typewriterUses = "writo.typewriterUses"
        static let migrated = "o.migrated.v2"
    }

    private init() {
        Self.migrateIfNeeded(UserDefaults.standard)
        let defaults = UserDefaults.standard
        theme = ThemeMode(rawValue: defaults.string(forKey: Keys.theme) ?? "") ?? .system
        isPinned = defaults.bool(forKey: Keys.pinned)
        typewriter = defaults.bool(forKey: Keys.typewriter)
        typewriterUses = defaults.integer(forKey: Keys.typewriterUses)
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func applyTheme() {
        NSApp.appearance = theme.appearance
    }

    func cycleTheme() {
        let isDark = NSApp.effectiveAppearance.isDark
        switch theme {
        case .system: theme = isDark ? .light : .dark
        case .light: theme = .dark
        case .dark: theme = .light
        }
    }

    func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("[o] launch at login: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// Eski ayrı uygulamaların tercihlerini bir kez devralır.
    private static func migrateIfNeeded(_ defaults: UserDefaults) {
        guard !defaults.bool(forKey: Keys.migrated) else { return }
        defaults.set(true, forKey: Keys.migrated)
        let writo = UserDefaults(suiteName: "com.writo.app")
        let candidates: [String?] = [
            writo?.string(forKey: "WritoThemeMode"),
            UserDefaults(suiteName: "com.lowgame.clippo")?.string(forKey: "ClippoThemeMode"),
            UserDefaults(suiteName: "com.lowgame.doto")?.string(forKey: "appTheme"),
            UserDefaults(suiteName: "com.lowgame.pomo")?.string(forKey: "appTheme")
        ]
        if defaults.string(forKey: Keys.theme) == nil,
           let theme = candidates.compactMap({ $0 }).first(where: { ThemeMode(rawValue: $0) != nil }) {
            defaults.set(theme, forKey: Keys.theme)
        }
        if let writo {
            if writo.object(forKey: "WritoTypewriterMode") != nil {
                defaults.set(writo.bool(forKey: "WritoTypewriterMode"), forKey: Keys.typewriter)
            }
            defaults.set(writo.integer(forKey: "WritoTypewriterUsageCount"), forKey: Keys.typewriterUses)
        }
    }
}
