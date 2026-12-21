import AppKit
import SwiftUI

/// writo ayrı, gerçek bir pencere: açıkken o Dock'ta ve ⌘-Tab'de görünür, kapanınca menü çubuğuna çekilir.
@MainActor
final class WritoWindow: NSObject, NSWindowDelegate {
    static let shared = WritoWindow()

    private var window: NSWindow?
    var isKey: Bool { window?.isKeyWindow ?? false }
    var isVisible: Bool { window?.isVisible ?? false }

    func show() {
        let store = WritoStore.shared
        store.load()
        let window = self.window ?? makeWindow()
        self.window = window
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        store.editorFocusToken += 1
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 600), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "writo"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.tabbingMode = .disallowed
        window.backgroundColor = Ink.background
        window.minSize = NSSize(width: 680, height: 440)
        window.isReleasedWhenClosed = false
        window.delegate = self
        let host = NSHostingView(rootView: WritoView(store: WritoStore.shared, settings: Settings.shared))
        host.sizingOptions = []
        window.contentView = host
        if !window.setFrameUsingName("writo") { window.center() }
        window.setFrameAutosaveName("writo")
        return window
    }

    func windowWillClose(_ notification: Notification) {
        WritoStore.shared.flushActive()
        DispatchQueue.main.async {
            if NSApp.windows.allSatisfy({ !$0.isVisible || $0 is NSPanel || $0.className.contains("StatusBar") }) {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        WritoStore.shared.flushActive()
    }
}
