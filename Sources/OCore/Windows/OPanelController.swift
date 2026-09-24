import AppKit
import SwiftUI

final class OPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        // Esc: close panel
        if event.keyCode == 53 {
            OPanelController.shared.closePanel()
            return
        }

        // Cmd+S: Save all to iCloud
        if (event.charactersIgnoringModifiers?.lowercased() == "s" || event.keyCode == 1) && event.modifierFlags.contains(.command) {
            CloudSyncManager.shared.saveAllToiCloud()
            return
        }

        // 1..4: Quick toggle family apps
        if let chars = event.charactersIgnoringModifiers,
           let num = Int(chars), num >= 1 && num <= 4,
           !event.modifierFlags.contains(.command),
           !event.modifierFlags.contains(.control) {
            let apps = FamilyAppId.allCases
            if num - 1 < apps.count {
                AppManager.shared.toggleApp(apps[num - 1])
                return
            }
        }

        super.keyDown(with: event)
    }
}

@MainActor
public final class OPanelController: NSObject, NSWindowDelegate {
    public static let shared = OPanelController()

    private var statusItem: NSStatusItem?
    private var panel: OPanel?
    private var eventMonitor: Any?

    private override init() {
        super.init()
    }

    public func start() {
        setupStatusItem()
        setupPanel()
        setupEventMonitor()

        // Inform other apps that o hub is active
        AppManager.shared.broadcastHubState(isRunning: true)
    }

    public func stop() {
        AppManager.shared.broadcastHubState(isRunning: false)
    }

    // MARK: - Status Item Setup ("o" minimal circle glyph)

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem?.button else { return }

        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let strokeColor = NSColor.labelColor
            strokeColor.setStroke()

            let center = CGPoint(x: 9.0, y: 9.0)
            let r: CGFloat = 5.2
            let strokeWidth: CGFloat = 1.4

            let path = NSBezierPath(ovalIn: NSRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            path.lineWidth = strokeWidth
            path.stroke()
            return true
        }
        image.isTemplate = true
        button.image = image

        button.target = self
        button.action = #selector(statusItemClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    // MARK: - Panel Setup

    private func setupPanel() {
        let popoverContent = OPopoverView(
            appManager: .shared,
            cloudSyncManager: .shared,
            launchManager: .shared,
            onClose: { [weak self] in
                self?.closePanel()
            }
        )

        let hostingView = NSHostingView(rootView: popoverContent)

        let panel = OPanel(
            contentRect: NSRect(x: 0, y: 0, width: 290, height: 260),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        panel.contentView = hostingView
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isMovableByWindowBackground = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.delegate = self

        self.panel = panel
    }

    private func setupEventMonitor() {
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self, let panel = self.panel, panel.isVisible else { return }
            let clickLocation = NSEvent.mouseLocation
            if !panel.frame.contains(clickLocation) {
                if let button = self.statusItem?.button,
                   let buttonWindow = button.window {
                    let buttonFrameOnScreen = buttonWindow.convertToScreen(button.frame)
                    if buttonFrameOnScreen.contains(clickLocation) {
                        return
                    }
                }
                self.closePanel()
            }
        }
    }

    @objc private func statusItemClicked() {
        guard let panel = panel, let button = statusItem?.button else { return }

        if panel.isVisible {
            closePanel()
        } else {
            showPanel(relativeTo: button)
        }
    }

    public func showPanel(relativeTo button: NSStatusBarButton) {
        guard let panel = panel else { return }

        let buttonFrame = button.window?.convertToScreen(button.frame) ?? .zero
        let panelWidth = panel.frame.width
        let x = buttonFrame.midX - (panelWidth / 2)
        let y = buttonFrame.minY - panel.frame.height - 4

        panel.setFrameOrigin(NSPoint(x: max(10, x), y: y))
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeFirstResponder(panel.contentView)
    }

    public func closePanel() {
        panel?.orderOut(nil)
    }

    public func windowDidResignKey(_ notification: Notification) {
        closePanel()
    }
}
