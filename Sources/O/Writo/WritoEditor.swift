import AppKit
import SwiftUI

/// writo'nun yazı yüzeyi. Metin NSTextView'da yaşar; SwiftUI yalnızca belge, mod veya arama değişince dokunur.
/// Tipografi belge yüklenirken bir kez uygulanır (eski sürüm her tuşta tüm metne yeniden uyguluyordu).
struct WritoEditor: NSViewRepresentable {
    let documentID: UUID
    let isEditable: Bool
    let typewriter: Bool
    let highlight: String
    let focusToken: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> EditorScrollView {
        let scroll = EditorScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false

        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(containerSize: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)

        let textView = EditorTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), textContainer: container)
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.focusRingType = .none
        textView.insertionPointColor = Ink.foreground
        textView.selectedTextAttributes = [.backgroundColor: Ink.selection, .foregroundColor: Ink.foreground]
        textView.typingAttributes = EditorTextView.baseAttributes
        textView.defaultParagraphStyle = EditorTextView.paragraph
        textView.delegate = context.coordinator
        scroll.documentView = textView
        scroll.editor = textView

        let coordinator = context.coordinator
        coordinator.textView = textView
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(coordinator, selector: #selector(Coordinator.didScroll(_:)), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        NotificationCenter.default.addObserver(coordinator, selector: #selector(Coordinator.imagesChanged(_:)), name: .writoImagesChanged, object: nil)
        return scroll
    }

    func updateNSView(_ scroll: EditorScrollView, context: Context) {
        let coordinator = context.coordinator
        guard let textView = coordinator.textView else { return }
        var reloaded = false
        if coordinator.documentID != documentID {
            coordinator.load(documentID, text: WritoStore.shared.content(of: documentID))
            reloaded = true
        }
        if textView.isEditable != isEditable { textView.isEditable = isEditable }
        if scroll.typewriter != typewriter || reloaded {
            scroll.typewriter = typewriter
            textView.setTypewriter(typewriter)
        }
        if coordinator.highlight != highlight || reloaded {
            coordinator.highlight = highlight
            textView.highlight(highlight, scroll: !highlight.isEmpty)
        }
        if coordinator.focusToken != focusToken || reloaded {
            coordinator.focusToken = focusToken
            DispatchQueue.main.async { [weak textView] in
                guard let textView, let window = textView.window else { return }
                window.makeFirstResponder(textView)
            }
        }
        if reloaded {
            DispatchQueue.main.async { coordinator.reportScroll() }
        }
    }

    static func dismantleNSView(_ scroll: EditorScrollView, coordinator: Coordinator) {
        NotificationCenter.default.removeObserver(coordinator)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        weak var textView: EditorTextView?
        var documentID: UUID?
        var highlight = ""
        var focusToken = -1
        private var isLoading = false

        func load(_ id: UUID, text: String) {
            guard let textView, let storage = textView.textStorage else { return }
            isLoading = true
            documentID = id
            storage.setAttributedString(NSAttributedString(string: text, attributes: EditorTextView.baseAttributes))
            textView.typingAttributes = EditorTextView.baseAttributes
            textView.undoManager?.removeAllActions()
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.scroll(.zero)
            textView.refreshImages()
            textView.setNeedsImageRefresh()
            textView.resetFocus()
            isLoading = false
        }

        func textDidChange(_ notification: Notification) {
            guard !isLoading, let textView, let id = documentID else { return }
            WritoStore.shared.editorChanged(id, textView.string)
            textView.refreshImages()
            textView.followCaret()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isLoading, let textView else { return }
            textView.updateFocus()
            textView.updateTypingAttributesForCaret()
            if textView.isTypewriter { textView.followCaret() }
        }

        @objc func imagesChanged(_ notification: Notification) {
            textView?.setNeedsImageRefresh()
        }

        @objc func didScroll(_ notification: Notification) {
            reportScroll()
        }

        func reportScroll() {
            guard let textView, let scroll = textView.enclosingScrollView else { return }
            let visible = scroll.contentView.bounds
            let range = textView.frame.height - visible.height
            let percent = range > 1 ? Int((min(max(visible.minY / range, 0), 1) * 100).rounded()) : 0
            if WritoStore.shared.scrollPercent != percent { WritoStore.shared.scrollPercent = percent }
        }
    }
}

/// Metin sütununu 700 pt'de ortalar; daktilo modunda üst/alt boşluk ekranın %40'ı olur.
final class EditorScrollView: NSScrollView {
    weak var editor: EditorTextView?
    var typewriter = false {
        didSet { if typewriter != oldValue { updateInsets() } }
    }

    private var lastHeight: CGFloat = 0

    override func tile() {
        super.tile()
        updateInsets()
        // Pencere yüksekliği değişince sığdır modundaki uzun resimlerin sınırı da değişir.
        if contentSize.height != lastHeight {
            lastHeight = contentSize.height
            editor?.setNeedsImageRefresh()
        }
    }

    func updateInsets() {
        guard let editor else { return }
        let size = contentSize
        guard size.width > 0, size.height > 0 else { return }
        let horizontal = max(48, ((size.width - 700) / 2).rounded())
        let vertical = typewriter ? max(36, (size.height * 0.4).rounded()) : 36
        let inset = NSSize(width: horizontal, height: vertical)
        if editor.textContainerInset != inset {
            editor.textContainerInset = inset
            editor.minSize = NSSize(width: 0, height: size.height)
            editor.setNeedsImageRefresh()
        }
    }
}

final class EditorTextView: NSTextView {
    static let font = Typeface.charterNS(18.5)
    static let paragraph: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 0.5
        style.paragraphSpacing = 0
        return style
    }()
    static let baseAttributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: Ink.foreground,
        .paragraphStyle: paragraph,
        .kern: 0.38
    ]

    private(set) var isTypewriter = false
    private var focusedParagraph: NSRange?
    private var hasHighlights = false

    // Resimler (WritoImages.swift)
    var imageViews: [WritoImageView] = []
    var hasImageLines = false
    var imageRefreshScheduled = false
    var quickLookURL: URL?

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged { setNeedsImageRefresh() }
    }

    // MARK: Daktilo modu

    func setTypewriter(_ on: Bool) {
        isTypewriter = on
        focusedParagraph = nil
        guard let layoutManager else { return }
        let full = NSRange(location: 0, length: (string as NSString).length)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
        if on {
            updateFocus()
            DispatchQueue.main.async { [weak self] in self?.followCaret(animated: false) }
        }
        updateImageDimming()
    }

    func resetFocus() {
        focusedParagraph = nil
        if isTypewriter { updateFocus() }
    }

    /// Yalnızca etkin paragraf değiştiğinde çalışır; aynı paragrafta yazarken hiçbir şey yapmaz.
    func updateFocus() {
        guard isTypewriter, let layoutManager else { return }
        let text = string as NSString
        let paragraph = text.paragraphRange(for: selectedRange())
        if let focusedParagraph, focusedParagraph.location == paragraph.location { return }
        focusedParagraph = paragraph
        let full = NSRange(location: 0, length: text.length)
        layoutManager.addTemporaryAttribute(.foregroundColor, value: Ink.dim, forCharacterRange: full)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: paragraph)
        updateImageDimming()
    }

    /// Daktilo modunda imleci dikeyde ortada tutar.
    func followCaret(animated: Bool = false) {
        guard isTypewriter, let layoutManager, let textContainer, let scroll = enclosingScrollView else { return }
        let text = string as NSString
        let paragraph = text.paragraphRange(for: selectedRange())
        if focusedParagraph?.location != paragraph.location { updateFocus() }
        let location = min(selectedRange().location, text.length)
        let caret: NSRect
        if text.length == 0 || location == text.length && (text.length == 0 || text.character(at: text.length - 1) == 10) {
            caret = layoutManager.extraLineFragmentRect.isEmpty
                ? layoutManager.usedRect(for: textContainer)
                : layoutManager.extraLineFragmentRect
        } else {
            let glyph = layoutManager.glyphIndexForCharacter(at: min(location, max(0, text.length - 1)))
            caret = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        }
        let clip = scroll.contentView
        let target = caret.midY + textContainerOrigin.y - clip.bounds.height / 2
        let maxY = max(0, frame.height - clip.bounds.height)
        let y = min(max(0, target), maxY).rounded()
        guard abs(clip.bounds.minY - y) > 1 else { return }
        clip.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(clip)
    }

    // MARK: Arama vurgusu

    func highlight(_ query: String, scroll: Bool) {
        guard let layoutManager else { return }
        let text = string as NSString
        let full = NSRange(location: 0, length: text.length)
        if hasHighlights {
            layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: full)
            hasHighlights = false
        }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty, text.length > 0 else { return }
        var search = full
        var first: NSRange?
        while search.length > 0 {
            let found = text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive], range: search)
            if found.location == NSNotFound { break }
            layoutManager.addTemporaryAttribute(.backgroundColor, value: Ink.highlight, forCharacterRange: found)
            hasHighlights = true
            if first == nil { first = found }
            let next = found.location + max(found.length, 1)
            search = NSRange(location: next, length: text.length - next)
        }
        if scroll, let first { scrollRangeToVisible(first) }
    }

    // MARK: Davranış

    /// Resim varsa resim (kendi satırına, images/ altına), yoksa düz metin.
    override func paste(_ sender: Any?) {
        if insertImages(from: .general, at: selectedRange()) { return }
        pasteAsPlainText(sender)
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        super.readablePasteboardTypes + [.fileURL, .png, .tiff]
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        if isEditable, !WritoImages.incoming(from: pasteboard).isEmpty {
            let index = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
            window?.makeFirstResponder(self)
            return insertImages(from: pasteboard, at: NSRange(location: index, length: 0))
        }
        return super.performDragOperation(sender)
    }

    override var acceptsFirstResponder: Bool { true }
}
