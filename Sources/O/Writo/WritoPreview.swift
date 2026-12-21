import AppKit
import SwiftUI
import OKit

/// writo'nun önizlemesi: notun Markdown'u Foundation'ın çözümleyicisiyle (CommonMark + tablolar) yerel metne çevrilir
/// ve salt okunur bir NSTextView'da, editörle aynı 700 pt sütunda çizilir. Resimler editörün önbelleğinden gelir.
/// Kutu, zemin ya da çizgi yok (RULES.md): bloklar boşluk, girinti, yazı ağırlığı ve gri tonla ayrışır.
struct WritoPreview: NSViewRepresentable {
    let documentID: UUID
    let text: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WritoPreviewScrollView {
        let scroll = WritoPreviewScrollView()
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

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), textContainer: container)
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.drawsBackground = false
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.importsGraphics = false
        textView.focusRingType = .none
        textView.selectedTextAttributes = [.backgroundColor: Ink.selection, .foregroundColor: Ink.foreground]
        textView.linkTextAttributes = [
            .foregroundColor: Ink.foreground,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .underlineColor: Ink.faint,
            .cursor: NSCursor.pointingHand
        ]
        scroll.documentView = textView
        scroll.preview = textView

        let coordinator = context.coordinator
        coordinator.textView = textView
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(coordinator, selector: #selector(Coordinator.didScroll(_:)), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        NotificationCenter.default.addObserver(coordinator, selector: #selector(Coordinator.imagesChanged(_:)), name: .writoImagesChanged, object: nil)
        return scroll
    }

    func updateNSView(_ scroll: WritoPreviewScrollView, context: Context) {
        let coordinator = context.coordinator
        guard let textView = coordinator.textView else { return }
        guard coordinator.documentID != documentID || coordinator.text != text else { return }
        let first = coordinator.documentID == nil
        let sameDocument = coordinator.documentID == documentID
        coordinator.documentID = documentID
        coordinator.text = text
        let keep = scroll.contentView.bounds.origin
        textView.textStorage?.setAttributedString(MarkdownRender.render(text))
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        DispatchQueue.main.async { [weak textView] in
            guard let textView, let scroll = textView.enclosingScrollView else { return }
            scroll.layoutSubtreeIfNeeded()
            textView.layoutManager?.ensureLayout(for: textView.textContainer!)
            let clip = scroll.contentView
            let range = max(0, textView.frame.height - clip.bounds.height)
            // İlk açılışta editörün bulunduğu yere gelir; aynı not yenilenirse yerinde kalır.
            let y: CGFloat = first ? (range * CGFloat(WritoStore.shared.scrollPercent) / 100).rounded() : sameDocument ? min(keep.y, range) : 0
            clip.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(clip)
            if first { textView.window?.makeFirstResponder(textView) }
            coordinator.reportScroll()
        }
    }

    static func dismantleNSView(_ scroll: WritoPreviewScrollView, coordinator: Coordinator) {
        NotificationCenter.default.removeObserver(coordinator)
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var textView: NSTextView?
        var documentID: UUID?
        var text = ""

        @objc func imagesChanged(_ notification: Notification) {
            guard let textView, let storage = textView.textStorage else { return }
            storage.setAttributedString(MarkdownRender.render(text))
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

/// Editörle aynı ölçü: metin 700 pt'de ortalı, üstte ve altta 36 pt.
final class WritoPreviewScrollView: NSScrollView {
    weak var preview: NSTextView?

    override func tile() {
        super.tile()
        guard let preview else { return }
        let size = contentSize
        guard size.width > 0, size.height > 0 else { return }
        let inset = NSSize(width: max(48, ((size.width - 700) / 2).rounded()), height: 36)
        if preview.textContainerInset != inset {
            preview.textContainerInset = inset
            preview.minSize = NSSize(width: 0, height: size.height)
        }
    }
}

// MARK: - Markdown → metin

@MainActor
enum MarkdownRender {
    static let size: CGFloat = 18.5
    static let body = Typeface.charterNS(size)
    static let mono = NSFont.monospacedSystemFont(ofSize: 15, weight: .regular)

    private enum Block: Equatable {
        case paragraph, header(Int), item(depth: Int), quote, code, rule, row(header: Bool, columns: Int)
    }

    static func render(_ text: String) -> NSAttributedString {
        let out = NSMutableAttributedString()
        guard !text.isEmpty, let parsed = try? AttributedString(
            markdown: text,
            options: .init(allowsExtendedAttributes: false, interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        ) else { return out }

        // Resim genişlikleri (`"width=50%"`) başlıkta durur; çözümleyici başlığı taşımaz, kaynak satırlardan alınır.
        var widths: [String: (path: String, percent: Int?)] = [:]
        for image in MarkdownImage.scan(text as NSString) {
            widths[image.path.removingPercentEncoding ?? image.path] = (image.path, image.widthPercent)
        }

        var lastBlock: Int?
        var lastKind: Block?
        var lastItem: Int?
        var lastCell: Int?
        var lastList: Int?
        var style = NSParagraphStyle()

        for run in parsed.runs {
            let components = run.presentationIntent?.components ?? []
            let cell = components.first { if case .tableCell = $0.kind { return true } else { return false } }
            let block = components.first { if case .tableCell = $0.kind { return false } else { return true } }
            let kind = Self.kind(of: components)
            var piece = String(parsed[run.range].characters)

            if block?.identity != lastBlock {
                if out.length > 0 { out.append(NSAttributedString(string: "\n", attributes: [.font: body, .paragraphStyle: style])) }
                // Liste bittiğinde ya da yeni bir liste başladığında araya boşluk: iki liste ya da liste ve alıntı yapışmaz.
                let list = components.last { component in
                    switch component.kind { case .orderedList, .unorderedList: return true; default: return false }
                }?.identity
                let wasList: Bool = { if case .item = lastKind { return true } else { return false } }()
                let gap = lastKind != nil && (list == nil ? wasList : list != lastList)
                lastList = list
                style = paragraphStyle(kind, after: lastKind, gap: gap)
                if case .item(let depth) = kind {
                    let item = components.first { if case .listItem = $0.kind { return true } else { return false } }
                    if let item, item.identity != lastItem {
                        lastItem = item.identity
                        var marker = listMarker(components, depth: depth)
                        if piece.hasPrefix("[ ] ") { marker = "○"; piece.removeFirst(4) }
                        else if piece.lowercased().hasPrefix("[x] ") { marker = "●"; piece.removeFirst(4) }
                        out.append(NSAttributedString(string: marker + "\t", attributes: [.font: body, .foregroundColor: Ink.neutral, .paragraphStyle: style]))
                    } else {
                        // Aynı maddenin ikinci paragrafı: madde işareti yok, girinti aynı.
                        out.append(NSAttributedString(string: "\t", attributes: [.font: body, .paragraphStyle: style]))
                    }
                }
                lastBlock = block?.identity
                lastKind = kind
                lastCell = cell?.identity
            } else if let cell, cell.identity != lastCell {
                out.append(NSAttributedString(string: "\t", attributes: [.font: body, .paragraphStyle: style]))
                lastCell = cell.identity
            }

            var attributes = inlineAttributes(run, kind: kind)
            attributes[.paragraphStyle] = style

            switch kind {
            case .code:
                // Her satır ayrı paragraf: boşluk yalnızca bloğun önünde ve arkasında.
                if piece.hasSuffix("\n") { piece.removeLast() }
                let lines = piece.components(separatedBy: "\n")
                for (index, line) in lines.enumerated() {
                    let lineStyle = (style.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
                    lineStyle.paragraphSpacingBefore = index == 0 ? 4 : 0
                    lineStyle.paragraphSpacing = index == lines.count - 1 ? 18 : 0
                    attributes[.paragraphStyle] = lineStyle
                    out.append(NSAttributedString(string: index == 0 ? line : "\n" + line, attributes: attributes))
                    style = lineStyle
                }
                continue
            case .rule:
                let attachment = NSTextAttachment()
                attachment.attachmentCell = RuleCell()
                let rule = NSMutableAttributedString(attachment: attachment)
                rule.addAttributes([.paragraphStyle: style], range: NSRange(location: 0, length: rule.length))
                out.append(rule)
                continue
            default:
                break
            }

            if let url = run.imageURL {
                let key = url.relativeString.removingPercentEncoding ?? url.relativeString
                let source = widths[key] ?? (url.relativeString, nil)
                if WritoImages.shared.url(for: source.path) != nil, let natural = WritoImages.shared.naturalSize(for: source.path) {
                    let attachment = NSTextAttachment()
                    attachment.attachmentCell = ImageCell(path: source.path, percent: source.percent, natural: natural)
                    let image = NSMutableAttributedString(attachment: attachment)
                    let centered = (style.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
                    centered.alignment = .center
                    style = centered
                    image.addAttributes([.paragraphStyle: centered], range: NSRange(location: 0, length: image.length))
                    out.append(image)
                } else if !piece.isEmpty {
                    attributes[.foregroundColor] = Ink.neutral
                    out.append(NSAttributedString(string: piece, attributes: attributes))
                }
                continue
            }

            if let inline = run.inlinePresentationIntent {
                if inline.contains(.softBreak) { piece = " " }
                if inline.contains(.lineBreak) { piece = "\u{2028}" }
            }
            out.append(NSAttributedString(string: piece, attributes: attributes))
        }
        // Paragraf biçimi paragrafın tamamına (satır sonu dahil) uygulanmalı: her paragrafın son biçimi esas alınır.
        let string = out.string as NSString
        var location = 0
        while location < string.length {
            let range = string.paragraphRange(for: NSRange(location: location, length: 0))
            let last = max(range.location, NSMaxRange(range) - 1)
            let lastStyle = out.attribute(.paragraphStyle, at: string.character(at: last) == 10 && last > range.location ? last - 1 : last, effectiveRange: nil)
            if let lastStyle { out.addAttribute(.paragraphStyle, value: lastStyle, range: range) }
            location = NSMaxRange(range)
        }
        return out
    }

    private static func kind(of components: [PresentationIntent.IntentType]) -> Block {
        var depth = 0
        var result: Block?
        for component in components {
            switch component.kind {
            case .header(let level): result = result ?? .header(level)
            case .codeBlock: result = result ?? .code
            case .thematicBreak: result = result ?? .rule
            case .tableHeaderRow:
                let columns = components.compactMap { if case .table(let columns) = $0.kind { return columns.count } else { return nil } }.first ?? 2
                result = result ?? .row(header: true, columns: columns)
            case .tableRow:
                let columns = components.compactMap { if case .table(let columns) = $0.kind { return columns.count } else { return nil } }.first ?? 2
                result = result ?? .row(header: false, columns: columns)
            case .listItem: depth += 1
            case .blockQuote where depth == 0: result = result ?? .quote
            default: break
            }
        }
        if let result, result != .paragraph { return result }
        return depth > 0 ? .item(depth: depth) : components.contains(where: { $0.kind == .blockQuote }) ? .quote : .paragraph
    }

    private static func listMarker(_ components: [PresentationIntent.IntentType], depth: Int) -> String {
        for (index, component) in components.enumerated() {
            guard case .listItem(let ordinal) = component.kind else { continue }
            if index + 1 < components.count, case .orderedList = components[index + 1].kind { return "\(ordinal)." }
            return depth > 1 ? "◦" : "•"
        }
        return "•"
    }

    private static func paragraphStyle(_ kind: Block, after previous: Block?, gap: Bool) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        style.paragraphSpacing = 14
        switch kind {
        case .paragraph:
            break
        case .header(let level):
            style.paragraphSpacingBefore = previous == nil ? 0 : level <= 2 ? 22 : 14
            style.paragraphSpacing = level <= 2 ? 10 : 6
            style.lineSpacing = 1
        case .item(let depth):
            let indent = CGFloat(depth) * 26
            style.headIndent = indent
            style.firstLineHeadIndent = indent - 22
            style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
            style.defaultTabInterval = 26
            style.paragraphSpacing = 6
        case .quote:
            style.headIndent = 26
            style.firstLineHeadIndent = 26
        case .code:
            style.headIndent = 26
            style.firstLineHeadIndent = 26
            style.lineSpacing = 2
        case .rule:
            style.paragraphSpacingBefore = 6
            style.paragraphSpacing = 18
        case .row(_, let columns):
            let width: CGFloat = 640 / CGFloat(max(columns, 1))
            style.tabStops = (1..<max(columns, 2)).map { NSTextTab(textAlignment: .left, location: CGFloat($0) * width) }
            style.paragraphSpacing = 6
            style.lineSpacing = 2
        }
        if gap { style.paragraphSpacingBefore = max(style.paragraphSpacingBefore, 12) }
        return style
    }

    private static func inlineAttributes(_ run: AttributedString.Runs.Run, kind: Block) -> [NSAttributedString.Key: Any] {
        var font = body
        var color = Ink.foreground
        switch kind {
        case .header(let level):
            font = Typeface.charterNS([30, 24, 21, size, size, size][min(max(level, 1), 6) - 1])
            font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        case .code:
            font = mono
        case .quote:
            color = Ink.neutral
        case .row(let header, _):
            if header { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
        default:
            break
        }
        var attributes: [NSAttributedString.Key: Any] = [.kern: 0.38]
        if let inline = run.inlinePresentationIntent {
            if inline.contains(.stronglyEmphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
            if inline.contains(.emphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
            if inline.contains(.code) {
                font = NSFont.monospacedSystemFont(ofSize: font.pointSize * 0.84, weight: .regular)
                attributes[.kern] = 0
            }
            if inline.contains(.strikethrough) {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                color = Ink.neutral
            }
        }
        if let link = run.link { attributes[.link] = link }
        if kind == .code { attributes[.kern] = 0 }
        attributes[.font] = font
        attributes[.foregroundColor] = color
        return attributes
    }
}

// MARK: - Ekler

/// Resim: editördeki gibi sütuna göre boyutlanır (genişlik yüzdesi, sığdır, görünür yüksekliğin %80'i),
/// pencereyle birlikte yeniden ölçülür; görüntü ekran pikseli kadar çözülür ve önbellekten gelir.
private final class ImageCell: NSTextAttachmentCell {
    let path: String
    let percent: Int?
    let natural: CGSize

    init(path: String, percent: Int?, natural: CGSize) {
        self.path = path
        self.percent = percent
        self.natural = natural
        super.init(textCell: "")
    }

    required init(coder: NSCoder) { fatalError("init(coder:) kullanılmaz") }

    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect, glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        let column = max(1, lineFrag.width - textContainer.lineFragmentPadding * 2)
        var maxHeight = CGFloat.greatestFiniteMagnitude
        if let scroll = textContainer.textView?.enclosingScrollView, scroll.contentSize.height > 100 {
            maxHeight = (scroll.contentSize.height * 0.8).rounded()
        }
        let size = MarkdownImage.displaySize(natural: natural, column: column, widthPercent: percent, maxHeight: maxHeight)
        return NSRect(x: 0, y: 0, width: size.width.rounded(), height: size.height.rounded())
    }

    override func cellSize() -> NSSize { natural }
    override func cellBaselineOffset() -> NSPoint { .zero }
    override func wantsToTrackMouse() -> Bool { false }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        let scale = controlView?.window?.backingScaleFactor ?? 2
        let pixels = Int(max(cellFrame.width, cellFrame.height) * scale)
        let image = WritoImages.shared.image(for: path, pixels: pixels) { [weak controlView] _ in
            controlView?.needsDisplay = true
        }
        guard let image else { return }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: cellFrame, xRadius: 4, yRadius: 4).addClip()
        NSImage(cgImage: image, size: cellFrame.size).draw(in: cellFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// `---`: sütun boyunca tek ince çizgi.
private final class RuleCell: NSTextAttachmentCell {
    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect, glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        NSRect(x: 0, y: 0, width: max(1, lineFrag.width - textContainer.lineFragmentPadding * 2), height: 12)
    }

    override func cellSize() -> NSSize { NSSize(width: 100, height: 12) }
    override func cellBaselineOffset() -> NSPoint { .zero }
    override func wantsToTrackMouse() -> Bool { false }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        Ink.hairline.setFill()
        NSRect(x: cellFrame.minX, y: cellFrame.midY.rounded(), width: cellFrame.width, height: 1).fill()
    }
}
