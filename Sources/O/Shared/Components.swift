import AppKit
import SwiftUI

// MARK: - Native menüler (SwiftUI popover yerine: anında açılır, paneli key olmaktan çıkarmaz)

enum MenuEntry {
    case action(String, key: String = "", modifiers: NSEvent.ModifierFlags = [.command], checked: Bool = false, enabled: Bool = true, run: () -> Void)
    case submenu(String, [MenuEntry])
    case separator
}

private final class MenuHandler: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func perform(_ sender: Any?) { run() }
}

enum NativeMenu {
    static func build(_ entries: [MenuEntry], title: String = "") -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        for entry in entries {
            switch entry {
            case let .action(title, key, modifiers, checked, enabled, run):
                let handler = MenuHandler(run)
                let item = NSMenuItem(title: title, action: #selector(MenuHandler.perform(_:)), keyEquivalent: key)
                item.keyEquivalentModifierMask = key.isEmpty ? [] : modifiers
                item.target = handler
                item.representedObject = handler
                item.state = checked ? .on : .off
                item.isEnabled = enabled
                menu.addItem(item)
            case let .submenu(title, children):
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                item.submenu = build(children, title: title)
                menu.addItem(item)
            case .separator:
                menu.addItem(.separator())
            }
        }
        return menu
    }

    /// Fare konumunda açar (ekran koordinatı).
    static func popUp(_ entries: [MenuEntry]) {
        build(entries).popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

// MARK: - Küçük geometrik düğmeler

struct MenuDot: View {
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(hovered ? Color.oForeground : Color.oNeutral.opacity(0.8))
                .frame(width: 6, height: 6)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

struct RingDotButton: View {
    let isActive: Bool
    var ring: CGFloat = 14
    var dot: CGFloat = 4
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        let color = isActive || hovered ? Color.oForeground : Color.oNeutral.opacity(0.6)
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(color, lineWidth: 1.2).frame(width: ring, height: ring)
                Circle().fill(color).frame(width: dot, height: dot)
            }
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

// MARK: - HUD (tam pencere mikro geri bildirim)

enum HUDKind: Equatable {
    case copied
    case saved
    case sent
    case shortcut(String)
    case toDoto(Int)

    var text: String {
        switch self {
        case .copied: return "copied"
        case .saved: return "saved to icloud"
        case .sent: return "sent to writo"
        case .shortcut: return "shortcut"
        case let .toDoto(count): return count == 1 ? "added to doto" : "\(count) tasks added to doto"
        }
    }
}

struct HUDOverlay: View {
    let kind: HUDKind

    var body: some View {
        ZStack {
            Color.oBackground.opacity(0.88)
            VStack(spacing: 8) {
                switch kind {
                case .copied:
                    Text("✓").font(Typeface.mono(30, .bold))
                case .saved:
                    Image(systemName: "icloud.fill").font(.system(size: 30, weight: .semibold))
                case .sent:
                    Text("→").font(Typeface.mono(30, .bold))
                case let .shortcut(display):
                    Text(display).font(Typeface.mono(24, .bold))
                case .toDoto:
                    Text("●").font(Typeface.mono(26, .bold))
                }
                Text(kind.text).font(Typeface.mono(14, .semibold))
            }
            .foregroundStyle(Color.oForeground)
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.oBackground))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.oHairline, lineWidth: 1))
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

// MARK: - İki adımlı yerinde onay (modal yok)

/// İlk tıklamada "silah" kurulur, 3 sn içinde ikinci tıklama işlemi yapar.
@MainActor
final class ArmTimer {
    private var task: DispatchWorkItem?

    func arm(_ disarm: @escaping () -> Void) {
        task?.cancel()
        let item = DispatchWorkItem(block: disarm)
        task = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: item)
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}

// MARK: - Hafif düz metin editörü (doto notları)

/// Yazarken SwiftUI'a her tuşta geri dönmez: metin NSTextView'da yaşar, değişiklik bir closure ile bildirilir.
struct PlainTextEditor: NSViewRepresentable {
    let documentID: UUID
    let initialText: () -> String
    var font: NSFont
    var placeholder: String = "start typing..."
    var focusToken: Int = 0
    let onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay

        let size = scroll.contentSize
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(containerSize: NSSize(width: size.width, height: .greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)

        let textView = PlaceholderTextView(frame: NSRect(origin: .zero, size: size), textContainer: container)
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: size.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.textContainer?.lineFragmentPadding = 0
        textView.font = font
        textView.textColor = Ink.foreground
        textView.insertionPointColor = Ink.foreground
        textView.selectedTextAttributes = [.backgroundColor: Ink.selection, .foregroundColor: Ink.foreground]
        textView.typingAttributes = [.font: font, .foregroundColor: Ink.foreground]
        textView.placeholder = placeholder
        textView.delegate = context.coordinator
        scroll.documentView = textView

        context.coordinator.textView = textView
        context.coordinator.load(id: documentID, text: initialText())
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onChange = onChange
        if coordinator.documentID != documentID {
            coordinator.load(id: documentID, text: initialText())
        }
        if coordinator.focusToken != focusToken {
            coordinator.focusToken = focusToken
            DispatchQueue.main.async { [weak textView = coordinator.textView] in
                guard let textView, let window = textView.window else { return }
                window.makeFirstResponder(textView)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        weak var textView: PlaceholderTextView?
        var documentID: UUID?
        var focusToken = 0
        var onChange: ((String) -> Void)?
        private var isLoading = false

        func load(id: UUID, text: String) {
            guard let textView else { return }
            documentID = id
            isLoading = true
            textView.string = text
            textView.undoManager?.removeAllActions()
            textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            isLoading = false
        }

        func textDidChange(_ notification: Notification) {
            guard !isLoading, let textView else { return }
            onChange?(textView.string)
        }
    }
}

final class PlaceholderTextView: NSTextView {
    var placeholder = ""

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !placeholder.isEmpty else { return }
        let origin = textContainerOrigin
        let padding = textContainer?.lineFragmentPadding ?? 0
        let rect = NSRect(x: origin.x + padding, y: origin.y, width: bounds.width - origin.x - padding, height: bounds.height - origin.y)
        NSAttributedString(string: placeholder, attributes: [
            .font: font ?? NSFont.systemFont(ofSize: 13),
            .foregroundColor: Ink.neutral.withAlphaComponent(0.6)
        ]).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    }

    override func didChangeText() {
        super.didChangeText()
        if string.utf16.count <= 1 { needsDisplay = true }
    }
}
