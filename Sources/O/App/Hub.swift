import AppKit
import Observation
import SwiftUI

enum HubTab: Int, CaseIterable, Identifiable {
    // Ham değerler kalıcı (o.tab): yeni sekmeler sona eklenir.
    case clippo, doto, pomo, noto

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .clippo: return "clippo"
        case .doto: return "doto"
        case .pomo: return "pomo"
        case .noto: return "noto"
        }
    }

    var height: CGFloat {
        switch self {
        case .clippo: return 440
        case .doto: return 480
        case .pomo: return 330
        case .noto: return 440
        }
    }
}

/// Tek menü çubuğu öğesi + tek panel. Panel etkinleştirmeyen (non-activating) bir NSPanel'dir:
/// önceki uygulama odağı korur, clippo'dan kopyalayıp hemen ⌘V yapılabilir.
@MainActor
@Observable
final class Hub: NSObject, NSWindowDelegate {
    static let shared = Hub()
    static let width: CGFloat = 360

    var tab: HubTab = HubTab(rawValue: UserDefaults.standard.integer(forKey: "o.tab")) ?? .clippo {
        didSet {
            UserDefaults.standard.set(tab.rawValue, forKey: "o.tab")
            if isSearching {
                isSearching = false
                HubSearch.shared.reset()
            }
            if tab != .clippo { ClipPreview.shared.hide() }
            resize()
            focusToken += 1
        }
    }
    var focusToken = 0
    private(set) var hud: HUDKind?

    @ObservationIgnored private(set) var panelWindow: HubPanel?
    @ObservationIgnored private var statusItem: NSStatusItem?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var mouseMonitor: Any?
    @ObservationIgnored private var hudWork: DispatchWorkItem?
    @ObservationIgnored private var lastStatus = ""

    var isOpen: Bool { panelWindow?.isVisible ?? false }
    /// ⌘K araması açık: etkin sekmenin yerine geçer.
    private(set) var isSearching = false

    private var panelHeight: CGFloat { isSearching ? max(tab.height, 440) : tab.height }

    func showSearch() {
        if !isOpen { show() }
        HubSearch.shared.reset()
        ClipPreview.shared.hide()
        isSearching = true
        resize()
        focusToken += 1
    }

    func endSearch() {
        guard isSearching else { return }
        isSearching = false
        HubSearch.shared.reset()
        resize()
        focusToken += 1
    }

    // MARK: Kurulum

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "o"
        if let button = item.button {
            button.image = StatusGlyph.ring
            button.imagePosition = .imageLeft
            button.target = self
            button.action = #selector(statusClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel("o")
        }
        statusItem = item
        PomoStore.shared.onChange = { Hub.shared.updateStatus() }
        updateStatus()
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            close()
            if let button = statusItem?.button {
                let menu = NativeMenu.build(HubMenu.entries())
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 5), in: button)
            }
        } else {
            toggle()
        }
    }

    /// Menü çubuğu: boştayken yalnız "o" halkası; pomo çalışırken/duraklatılmışken süre ve mod glifi.
    func updateStatus() {
        guard let button = statusItem?.button else { return }
        let pomo = PomoStore.shared
        let key: String
        if pomo.isIdle {
            key = "idle"
        } else {
            key = "\(pomo.mode.rawValue)|\(pomo.isRunning)|\(pomo.displayTime)"
        }
        guard key != lastStatus else { return }
        lastStatus = key
        if pomo.isIdle {
            button.image = StatusGlyph.ring
            button.attributedTitle = NSAttributedString()
            button.title = ""
        } else {
            switch (pomo.mode, pomo.isRunning) {
            case (.focus, true): button.image = StatusGlyph.dot
            case (.focus, false): button.image = StatusGlyph.ring
            case (.rest, _): button.image = StatusGlyph.ringDot
            }
            button.attributedTitle = NSAttributedString(string: " " + pomo.displayTime, attributes: StatusGlyph.titleAttributes)
        }
    }

    // MARK: Panel

    func toggle() {
        isOpen ? close() : show()
    }

    func show(_ tab: HubTab? = nil) {
        if let tab, tab != self.tab { self.tab = tab }
        let panel = panelWindow ?? makePanel()
        panelWindow = panel
        panel.isMovableByWindowBackground = Settings.shared.isPinned
        if !panel.isVisible || !Settings.shared.isPinned { position(panel) }
        panel.alphaValue = 1
        panel.makeKeyAndOrderFront(nil)
        focusToken += 1
        installMonitors()
    }

    func close() {
        HotKeyCenter.shared.cancelRecording()
        guard let panel = panelWindow, panel.isVisible else { return }
        ClipPreview.shared.hide()
        removeMonitors()
        DotoStore.shared.flush()
        NotoStore.shared.flush()
        panel.orderOut(nil)
        if isSearching {
            isSearching = false
            HubSearch.shared.reset()
        }
        hud = nil
    }

    func togglePin() {
        Settings.shared.isPinned.toggle()
        panelWindow?.isMovableByWindowBackground = Settings.shared.isPinned
        if !Settings.shared.isPinned, let panel = panelWindow, panel.isVisible { position(panel) }
    }

    /// Mikro geri bildirim (ör. "copied"), ardından isteğe bağlı eylem.
    func flash(_ kind: HUDKind, then action: (() -> Void)? = nil) {
        hudWork?.cancel()
        withAnimation(Motion.quick) { hud = kind }
        let work = DispatchWorkItem {
            MainActor.assumeIsolated {
                withAnimation(Motion.quick) { Hub.shared.hud = nil }
                action?()
            }
        }
        hudWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (kind == .copied ? 0.45 : 0.85), execute: work)
    }

    func saveAll() {
        ClippoStore.shared.flush(force: true)
        DotoStore.shared.flush(force: true)
        PomoStore.shared.flush(force: true)
        NotoStore.shared.flush(force: true)
        WritoStore.shared.saveToCloud()
        if isOpen { flash(.saved) }
    }

    private func makePanel() -> HubPanel {
        let panel = HubPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: panelHeight), styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self

        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 14
        effect.layer?.masksToBounds = true
        effect.maskImage = Self.roundedMask(radius: 14)

        let host = NSHostingView(rootView: HubView(hub: self, settings: Settings.shared))
        host.sizingOptions = []
        host.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            host.topAnchor.constraint(equalTo: effect.topAnchor),
            host.bottomAnchor.constraint(equalTo: effect.bottomAnchor)
        ])
        panel.contentView = effect
        return panel
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    private func position(_ panel: NSPanel) {
        let size = NSSize(width: Self.width, height: panelHeight)
        guard let button = statusItem?.button, let window = button.window else {
            panel.setContentSize(size)
            panel.center()
            return
        }
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = window.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? anchor
        var x = (anchor.midX - size.width / 2).rounded()
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        let y = anchor.minY - 6 - size.height
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    /// Sekme değişince üst kenar sabit kalarak yeniden boyutlanır.
    private func resize() {
        guard let panel = panelWindow, panel.isVisible else { return }
        var frame = panel.frame
        let height = panelHeight
        guard frame.height != height else { return }
        frame.origin.y += frame.height - height
        frame.size.height = height
        panel.setFrame(frame, display: true, animate: false)
    }

    // MARK: Olay izleyicileri (yalnızca panel açıkken)

    private func installMonitors() {
        if keyMonitor == nil {
            // Yerel izleyiciler her zaman ana iş parçacığında çağrılır.
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                nonisolated(unsafe) let event = event
                return MainActor.assumeIsolated { Hub.shared.handleKey(event) } ? nil : event
            }
        }
        if mouseMonitor == nil {
            mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
                MainActor.assumeIsolated {
                    let hub = Hub.shared
                    guard !Settings.shared.isPinned, let panel = hub.panelWindow else { return }
                    let point = NSEvent.mouseLocation
                    if !panel.frame.contains(point) && !ClipPreview.shared.contains(point) { hub.close() }
                }
            }
        }
    }

    private func removeMonitors() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        keyMonitor = nil
        mouseMonitor = nil
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let panel = panelWindow, event.window === panel || event.window === nil else { return false }
        if HotKeyCenter.shared.recording != nil {
            HotKeyCenter.shared.record(event)
            return true
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if flags == .command {
            switch key {
            case "1": tab = .clippo; return true
            case "2": tab = .doto; return true
            case "3": tab = .pomo; return true
            case "4": tab = .noto; return true
            case "5":
                close()
                WritoWindow.shared.show()
                return true
            case "k":
                isSearching ? endSearch() : showSearch()
                return true
            case "s": saveAll(); return true
            case "w": close(); return true
            case "q": NSApp.terminate(nil); return true
            case ",":
                NativeMenu.popUp(HubMenu.entries())
                return true
            case "a": return send(#selector(NSText.selectAll(_:)))
            case "c": return send(#selector(NSText.copy(_:)))
            case "v": return send(#selector(NSText.paste(_:)))
            case "x": return send(#selector(NSText.cut(_:)))
            case "z": return send(Selector(("undo:")))
            default: break
            }
        }
        if flags == [.command, .shift], key == "z" { return send(Selector(("redo:"))) }

        if isSearching {
            switch event.keyCode {
            case 126 where flags.isEmpty: HubSearch.shared.move(-1); return true
            case 125 where flags.isEmpty: HubSearch.shared.move(1); return true
            case 36, 76: HubSearch.shared.openSelected(); return true
            case 53: endSearch(); return true
            default: return false
            }
        }

        let handled: Bool
        switch tab {
        case .clippo: handled = ClippoActions.handle(event)
        case .doto: handled = DotoActions.handle(event)
        case .pomo: handled = isTyping ? false : PomoActions.handle(event)
        case .noto: handled = NotoActions.handle(event)
        }
        if handled { return true }

        if event.keyCode == 53 && flags.isEmpty {
            close()
            return true
        }
        return false
    }

    private var isTyping: Bool {
        panelWindow?.firstResponder is NSTextView
    }

    private func send(_ action: Selector) -> Bool {
        NSApp.sendAction(action, to: nil, from: panelWindow)
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        guard !Settings.shared.isPinned else { return }
        // Açılır menü ya da kaydetme paneli gibi geçici odak kayıplarında kapatma.
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let hub = Hub.shared
                guard let panel = hub.panelWindow, panel.isVisible, !panel.isKeyWindow else { return }
                if NSApp.modalWindow != nil { return }
                if let key = NSApp.keyWindow, key !== panel, key.className.contains("Menu") { return }
                hub.close()
            }
        }
    }
}

final class HubPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Menü çubuğu glifleri (bir kez çizilir)

@MainActor
enum StatusGlyph {
    static let ring = make { rect in
        let path = NSBezierPath(ovalIn: NSRect(x: rect.midX - 5.2, y: rect.midY - 5.2, width: 10.4, height: 10.4))
        path.lineWidth = 1.4
        path.stroke()
    }

    static let dot = make { rect in
        NSBezierPath(ovalIn: NSRect(x: rect.midX - 5.2, y: rect.midY - 5.2, width: 10.4, height: 10.4)).fill()
    }

    static let ringDot = make { rect in
        let path = NSBezierPath(ovalIn: NSRect(x: rect.midX - 5.2, y: rect.midY - 5.2, width: 10.4, height: 10.4))
        path.lineWidth = 1.4
        path.stroke()
        NSBezierPath(ovalIn: NSRect(x: rect.midX - 1.8, y: rect.midY - 1.8, width: 3.6, height: 3.6)).fill()
    }

    static let titleAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium),
        .baselineOffset: 0.5
    ]

    private static func make(_ draw: @escaping (NSRect) -> Void) -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            draw(rect)
            return true
        }
        image.isTemplate = true
        return image
    }
}

// MARK: - Ayarlar menüsü (paneldeki nokta, sağ tık, ⌘,)

@MainActor
enum HubMenu {
    static func entries() -> [MenuEntry] {
        let settings = Settings.shared
        return [
            .action("writo'yu Aç", key: "5") { Hub.shared.close(); WritoWindow.shared.show() },
            .separator,
            .submenu("Tema", ThemeMode.allCases.map { mode in
                MenuEntry.action(mode.title, checked: settings.theme == mode) { Settings.shared.theme = mode }
            }),
            .submenu("Kısayollar", HotKeyCenter.shared.menuEntries()),
            .action("Paneli Sabitle", checked: settings.isPinned) { Hub.shared.togglePin() },
            .action("Başlangıçta Aç", checked: settings.launchAtLogin) { Settings.shared.toggleLaunchAtLogin() },
            .separator,
            .action("iCloud'a Kaydet", key: "s") { Hub.shared.saveAll() },
            .separator,
            .action("o'dan Çık", key: "q") { NSApp.terminate(nil) }
        ]
    }
}
