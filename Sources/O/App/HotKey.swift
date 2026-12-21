import AppKit
import Carbon.HIToolbox
import Observation

/// Her yerden çalışan kısayolların eylemleri. Ham değerler Carbon kimliği olarak kullanılır.
enum HotKeyAction: UInt32, CaseIterable, Identifiable {
    case panel = 1, clippo, noto, writo, pomo, search

    var id: UInt32 { rawValue }

    var title: String {
        switch self {
        case .panel: return "Paneli Aç/Kapat"
        case .clippo: return "clippo"
        case .noto: return "noto"
        case .writo: return "writo"
        case .pomo: return "pomo Başlat/Duraklat"
        case .search: return "Her Şeyde Ara"
        }
    }

    /// Kayıt sırasında panelde görünen kısa ad.
    var label: String {
        switch self {
        case .panel: return "the panel"
        case .clippo: return "clippo"
        case .noto: return "noto"
        case .writo: return "writo"
        case .pomo: return "pomo"
        case .search: return "search"
        }
    }

    fileprivate var defaultsKey: String { "o.hotkey.\(rawValue)" }

    /// ⌃⌥ ile başlayan varsayılanlar uygulamaların kendi kısayollarıyla nadiren çakışır; pomo eski ⌥⌘P'sini korur.
    var defaultShortcut: Shortcut {
        let controlOption = UInt32(controlKey | optionKey)
        switch self {
        case .panel: return Shortcut(keyCode: UInt32(kVK_ANSI_O), modifiers: controlOption, key: "o")
        case .clippo: return Shortcut(keyCode: UInt32(kVK_ANSI_V), modifiers: controlOption, key: "v")
        case .noto: return Shortcut(keyCode: UInt32(kVK_ANSI_N), modifiers: controlOption, key: "n")
        case .writo: return Shortcut(keyCode: UInt32(kVK_ANSI_W), modifiers: controlOption, key: "w")
        case .pomo: return Shortcut(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(cmdKey | optionKey), key: "p")
        case .search: return Shortcut(keyCode: UInt32(kVK_ANSI_K), modifiers: controlOption, key: "k")
        }
    }
}

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    /// Carbon değiştiricileri (cmdKey, optionKey, controlKey, shiftKey).
    var modifiers: UInt32
    /// Menüde anahtar eşdeğeri olarak kullanılan karakter (charactersIgnoringModifiers).
    var key: String

    var eventModifiers: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        return flags
    }

    var display: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + Self.keyName(keyCode: keyCode, key: key)
    }

    static func keyName(keyCode: UInt32, key: String) -> String {
        switch Int(keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default: return functionKeys[Int(keyCode)] ?? key.uppercased()
        }
    }

    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20"
    ]

    static func isFunctionKey(_ keyCode: UInt16) -> Bool { functionKeys[Int(keyCode)] != nil }
}

/// Genel kısayollar (Carbon RegisterEventHotKey): Erişilebilirlik izni gerektirmez.
/// Ayarlar menüsünden yeniden kaydedilir; kayıt sırasında hepsi geçici olarak bırakılır.
@MainActor
@Observable
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    /// nil: kapalı.
    private(set) var shortcuts: [HotKeyAction: Shortcut] = [:]
    /// Başka bir uygulama aynı kısayolu tuttuğu için kaydedilemeyenler.
    private(set) var unavailable: Set<HotKeyAction> = []
    /// Panelde yeni kısayol beklenen eylem.
    private(set) var recording: HotKeyAction?

    @ObservationIgnored private var refs: [HotKeyAction: EventHotKeyRef] = [:]
    @ObservationIgnored private var handler: EventHandlerRef?
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        for action in HotKeyAction.allCases {
            if let data = defaults.data(forKey: action.defaultsKey) {
                if let shortcut = try? JSONDecoder().decode(Shortcut.self, from: data) { shortcuts[action] = shortcut }
            } else {
                shortcuts[action] = action.defaultShortcut
            }
        }
    }

    func install() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hotKey = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
            guard status == noErr else { return status }
            let id = hotKey.id
            DispatchQueue.main.async {
                MainActor.assumeIsolated { HotKeyCenter.shared.perform(id) }
            }
            return noErr
        }, 1, &spec, nil, &handler)
        registerAll()
    }

    func display(_ action: HotKeyAction) -> String {
        guard let shortcut = shortcuts[action] else { return "kapalı" }
        return unavailable.contains(action) ? "\(shortcut.display) (kullanımda)" : shortcut.display
    }

    // MARK: Kayıt

    private func registerAll() {
        unregisterAll()
        var failed: Set<HotKeyAction> = []
        for action in HotKeyAction.allCases {
            guard let shortcut = shortcuts[action] else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x6F6F6F6F), id: action.rawValue) // "oooo"
            let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs[action] = ref } else { failed.insert(action) }
        }
        if failed != unavailable { unavailable = failed }
    }

    private func unregisterAll() {
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs.removeAll()
    }

    private func perform(_ id: UInt32) {
        guard recording == nil, let action = HotKeyAction(rawValue: id) else { return }
        let hub = Hub.shared
        switch action {
        case .panel: hub.toggle()
        case .clippo: hub.isOpen && hub.tab == .clippo ? hub.close() : hub.show(.clippo)
        case .noto: hub.isOpen && hub.tab == .noto ? hub.close() : hub.show(.noto)
        case .writo:
            hub.close()
            WritoWindow.shared.show()
        case .pomo: PomoStore.shared.toggle()
        case .search: hub.isOpen && hub.isSearching ? hub.close() : hub.showSearch()
        }
    }

    // MARK: Yeni kısayol kaydı (panelde)

    func beginRecording(_ action: HotKeyAction) {
        unregisterAll()
        recording = action
        if !Hub.shared.isOpen { Hub.shared.show() }
    }

    func cancelRecording() {
        guard recording != nil else { return }
        recording = nil
        registerAll()
    }

    /// Kayıt sırasında panele gelen tuş: esc vazgeçer, ⌫ kapatır, değiştiricili tuş kaydeder.
    func record(_ event: NSEvent) {
        guard let action = recording else { return }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch event.keyCode {
        case 53 where flags.isEmpty:
            cancelRecording()
            return
        case 51, 117:
            recording = nil
            save(nil, for: action)
            registerAll()
            Hub.shared.flash(.shortcut("off"))
            return
        default:
            break
        }
        guard !flags.intersection([.command, .option, .control]).isEmpty || Shortcut.isFunctionKey(event.keyCode) else {
            NSSound.beep()
            return
        }
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        let shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers, key: event.charactersIgnoringModifiers?.lowercased() ?? "")
        if shortcuts.contains(where: { $0.key != action && $0.value == shortcut }) {
            NSSound.beep()
            Hub.shared.flash(.shortcut("in use"))
            return
        }
        let previous = shortcuts[action]
        recording = nil
        save(shortcut, for: action)
        registerAll()
        if unavailable.contains(action) {
            save(previous, for: action)
            registerAll()
            Hub.shared.flash(.shortcut("in use"))
        } else {
            Hub.shared.flash(.shortcut(shortcut.display))
        }
    }

    func resetDefaults() {
        for action in HotKeyAction.allCases {
            defaults.removeObject(forKey: action.defaultsKey)
            shortcuts[action] = action.defaultShortcut
        }
        registerAll()
    }

    private func save(_ shortcut: Shortcut?, for action: HotKeyAction) {
        shortcuts[action] = shortcut
        if let shortcut, let data = try? JSONEncoder().encode(shortcut) {
            defaults.set(data, forKey: action.defaultsKey)
        } else {
            // Boş veri: bilerek kapatıldı (anahtar yoksa varsayılan kullanılır).
            defaults.set(Data(), forKey: action.defaultsKey)
        }
    }

    // MARK: Menü

    func menuEntries() -> [MenuEntry] {
        var entries: [MenuEntry] = HotKeyAction.allCases.map { action in
            let record = { HotKeyCenter.shared.beginRecording(action) }
            if let shortcut = shortcuts[action], !unavailable.contains(action), !shortcut.key.isEmpty {
                // Kısayol menünün sağında yerel biçimde görünür.
                return MenuEntry.action(action.title, key: shortcut.key, modifiers: shortcut.eventModifiers, run: record)
            }
            return MenuEntry.action("\(action.title) — \(display(action))", run: record)
        }
        entries.append(.separator)
        entries.append(.action("Varsayılanlara Dön") { HotKeyCenter.shared.resetDefaults() })
        return entries
    }
}
