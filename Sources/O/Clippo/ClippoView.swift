import AppKit
import SwiftUI
import OKit

struct ClippoView: View {
    @Bindable var store: ClippoStore
    let hub: Hub
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchBar
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 8)
            if store.visible.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .onAppear { searchFocused = true }
        .onChange(of: hub.focusToken) { _, _ in searchFocused = true }
        .onChange(of: store.query) { _, _ in ClippoActions.previewFocused() }
        .onDisappear { ClipPreview.shared.hide() }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            TextField("", text: $store.query)
                .textFieldStyle(.plain)
                .font(Typeface.mono(12))
                .foregroundStyle(Color.oForeground)
                .focused($searchFocused)
            if !store.query.isEmpty {
                Text(store.matches.isEmpty ? "0" : "\(store.matchIndex + 1)/\(store.matches.count)")
                    .font(Typeface.mono(11, .medium))
                    .foregroundStyle(Color.oNeutral)
                    .monospacedDigit()
                Button {
                    store.query = ""
                } label: {
                    Text("×").font(.system(size: 13)).foregroundStyle(Color.oNeutral)
                        .frame(width: 18, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.oField))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.oHairline, lineWidth: 1))
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Text(store.items.isEmpty ? "no clips yet" : "no matching clips")
                .font(Typeface.mono(12))
                .foregroundStyle(Color.oNeutral)
            Text(store.items.isEmpty ? "copied text appears here automatically" : "press esc to clear filter")
                .font(Typeface.mono(11, .medium))
                .foregroundStyle(Color.oNeutral.opacity(0.7))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        let focused = store.focusedItem?.id
        let searching = !store.words.isEmpty
        let activeLocation = store.activeMatch?.location
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 2) {
                    ForEach(Array(store.visible.enumerated()), id: \.element.id) { index, item in
                        ClipRow(
                            item: item,
                            slot: !searching && index < 9 ? index + 1 : nil,
                            isFocused: item.id == focused,
                            words: store.words,
                            location: item.id == focused ? activeLocation : nil
                        )
                        .id(item.id)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            .onChange(of: focused) { _, id in
                guard let id else { return }
                proxy.scrollTo(id, anchor: searching ? .center : nil)
            }
        }
    }
}

private struct ClipRow: View {
    let item: ClipItem
    let slot: Int?
    let isFocused: Bool
    let words: [String]
    let location: Int?
    @State private var hovered = false
    @State private var armed = false
    @State private var arm = ArmTimer()

    var body: some View {
        HStack(spacing: 8) {
            Text(slot.map(String.init) ?? "")
                .font(Typeface.mono(10, .medium))
                .foregroundStyle(Color.oNeutral.opacity(0.7))
                .frame(width: 8)
            Text(highlighted)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: purge) {
                ZStack {
                    Circle().fill(armed ? Color.oForeground : Color.clear).frame(width: 18, height: 18)
                    Text("×").font(.system(size: 13)).foregroundStyle(armed ? Color.oBackground : Color.oNeutral)
                }
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hovered || armed ? 1 : 0)
            .allowsHitTesting(hovered || armed)
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(isFocused ? Color.oNeutral.opacity(0.22) : (hovered ? Color.oHover : Color.clear))
        )
        .contentShape(Rectangle())
        .onTapGesture { ClippoActions.copy(item) }
        .onHover { inside in
            hovered = inside
            if inside {
                ClippoActions.preview(item)
            } else {
                ClippoActions.leave(item)
            }
        }
    }

    private var highlighted: AttributedString {
        let text = ClipSearch.snippet(of: item.content, around: location, words: words, maxLength: words.isEmpty ? 90 : 48)
        var attributed = AttributedString(text)
        attributed.font = Typeface.mono(12)
        attributed.foregroundColor = Color.oForeground
        for range in ClipSearch.ranges(of: words, in: text) {
            guard let stringRange = Range(range, in: text), let target = Range(stringRange, in: attributed) else { continue }
            attributed[target].font = Typeface.mono(12, .heavy)
            attributed[target].backgroundColor = Color.oNeutral.opacity(0.38)
        }
        return attributed
    }

    private func purge() {
        if armed {
            arm.cancel()
            armed = false
            ClippoStore.shared.remove(item.id)
            ClipPreview.shared.hide()
        } else {
            withAnimation(Motion.quick) { armed = true }
            arm.arm { withAnimation(Motion.quick) { armed = false } }
        }
    }
}

// MARK: - Eylemler ve klavye

@MainActor
enum ClippoActions {
    static func copy(_ item: ClipItem) {
        ClippoStore.shared.copy(item)
        ClipPreview.shared.hide()
        Hub.shared.flash(.copied) { Hub.shared.close() }
    }

    static func preview(_ item: ClipItem) {
        let store = ClippoStore.shared
        let line = store.activeMatch?.clipID == item.id ? store.activeMatch?.line : nil
        ClipPreview.shared.show(item, words: store.words, activeLine: line)
    }

    static func leave(_ item: ClipItem) {
        ClipPreview.shared.scheduleHide()
    }

    /// Arama varken klavye odağındaki klibi gösterir; yoksa önizlemeyi kapatır.
    static func previewFocused() {
        let store = ClippoStore.shared
        if !store.words.isEmpty, let item = store.focusedItem {
            preview(item)
        } else {
            ClipPreview.shared.hide()
        }
    }

    /// Hub panelinin yerel klavye izleyicisinden gelir. true = olay tüketildi.
    static func handle(_ event: NSEvent) -> Bool {
        let store = ClippoStore.shared
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        switch event.keyCode {
        case 125, 126: // ↓ ↑
            guard flags.isEmpty else { return false }
            store.step(event.keyCode == 125 ? 1 : -1)
            if let item = store.focusedItem { preview(item) }
            return true
        case 36, 76: // return
            if store.words.isEmpty || flags.contains(.command) {
                if let item = store.focusedItem { copy(item) }
            } else {
                store.step(1)
                if let item = store.focusedItem { preview(item) }
            }
            return true
        case 53: // esc
            if !store.query.isEmpty {
                store.query = ""
                return true
            }
            return false
        default:
            break
        }
        if flags.isEmpty, store.query.isEmpty, let chars = event.charactersIgnoringModifiers,
           let digit = Int(chars), (1...9).contains(digit) {
            if store.visible.indices.contains(digit - 1) { copy(store.visible[digit - 1]) }
            return true
        }
        return false
    }
}

// MARK: - Önizleme paneli (tek, kalıcı, native)

@MainActor
final class ClipPreview: NSObject {
    static let shared = ClipPreview()

    private var panel: NSPanel?
    private var textView: PreviewTextView?
    private var renderedKey = ""
    private var item: ClipItem?
    private var hideWork: DispatchWorkItem?
    private(set) var mouseInside = false

    var isVisible: Bool { panel?.isVisible ?? false }

    func show(_ item: ClipItem, words: [String], activeLine: Int?) {
        guard let parent = Hub.shared.panelWindow, parent.isVisible else { return }
        hideWork?.cancel()
        let panel = self.panel ?? makePanel()
        self.item = item
        let key = "\(item.id)|\(words.joined(separator: " "))|\(activeLine ?? 0)"
        if key != renderedKey {
            renderedKey = key
            render(item, words: words, activeLine: activeLine)
        }
        position(panel, beside: parent)
        if !panel.isVisible { panel.orderFront(nil) }
    }

    /// 200 ms sonra: fare önizlemede değilse arama odağına döner ya da kapanır.
    func scheduleHide() {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.mouseInside else { return }
            ClippoActions.previewFocused()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    func hide() {
        hideWork?.cancel()
        panel?.orderOut(nil)
        mouseInside = false
    }

    func contains(_ point: NSPoint) -> Bool {
        guard let panel, panel.isVisible else { return false }
        return panel.frame.contains(point)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 400), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        let container = TrackingContainer(frame: panel.contentLayoutRect)
        container.onEnter = { [weak self] in
            self?.mouseInside = true
            self?.hideWork?.cancel()
        }
        container.onExit = { [weak self] in
            self?.mouseInside = false
            self?.scheduleHide()
        }

        let scroll = NSScrollView(frame: container.bounds.insetBy(dx: 1, dy: 1))
        scroll.autoresizingMask = [.width, .height]
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay

        let size = scroll.contentSize
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        layout.allowsNonContiguousLayout = true
        storage.addLayoutManager(layout)
        let textContainer = NSTextContainer(containerSize: NSSize(width: size.width, height: .greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layout.addTextContainer(textContainer)
        let textView = PreviewTextView(frame: NSRect(origin: .zero, size: size), textContainer: textContainer)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.minSize = NSSize(width: 0, height: size.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isEditable = false
        textView.isSelectable = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.onClick = { [weak self] in
            guard let item = self?.item else { return }
            ClippoActions.copy(item)
        }
        scroll.documentView = textView
        container.addSubview(scroll)
        panel.contentView = container

        self.panel = panel
        self.textView = textView
        return panel
    }

    private func render(_ item: ClipItem, words: [String], activeLine: Int?) {
        guard let textView else { return }
        let content = item.content.utf16.count > 200_000 ? String(item.content.prefix(200_000)) : item.content
        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let bold = NSFont.monospacedSystemFont(ofSize: 12, weight: .heavy)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 2
        let attributed = NSMutableAttributedString(string: content, attributes: [.font: font, .foregroundColor: Ink.foreground, .paragraphStyle: style])
        let ns = content as NSString
        var activeRange: NSRange?
        if let activeLine, activeLine > 0 {
            var line = 1
            var index = 0
            while line < activeLine, index < ns.length {
                index = NSMaxRange(ns.lineRange(for: NSRange(location: index, length: 0)))
                line += 1
            }
            if index <= ns.length {
                let range = ns.lineRange(for: NSRange(location: min(index, ns.length), length: 0))
                attributed.addAttribute(.backgroundColor, value: Ink.selection, range: range)
                activeRange = range
            }
        }
        for range in ClipSearch.ranges(of: words, in: content) {
            attributed.addAttributes([.font: bold, .backgroundColor: Ink.highlight], range: range)
        }
        textView.textStorage?.setAttributedString(attributed)
        if let activeRange {
            textView.layoutManager?.ensureLayout(forCharacterRange: activeRange)
            textView.scrollRangeToVisible(activeRange)
        } else {
            textView.scroll(.zero)
        }
    }

    private func position(_ panel: NSPanel, beside parent: NSWindow) {
        let visible = (parent.screen ?? NSScreen.main)?.visibleFrame ?? parent.frame
        let width: CGFloat = 340
        let gap: CGFloat = 6
        let left = parent.frame.minX - width - gap
        let x = left >= visible.minX ? left : min(parent.frame.maxX + gap, visible.maxX - width)
        panel.setFrame(NSRect(x: x, y: parent.frame.minY, width: width, height: parent.frame.height), display: false)
    }
}

private final class PreviewTextView: NSTextView {
    var onClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func resetCursorRects() { addCursorRect(visibleRect, cursor: .pointingHand) }
}

/// Yuvarlak köşeli, kenarlıklı kap; fare girişini/çıkışını bildirir.
final class TrackingContainer: NSView {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    var cornerRadius: CGFloat = 10

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = Ink.background.cgColor
        layer?.borderColor = Ink.hairline.cgColor
    }

    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }
}
