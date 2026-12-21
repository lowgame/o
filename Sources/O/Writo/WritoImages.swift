import AppKit
import ImageIO
import OKit
import QuickLookUI
import UniformTypeIdentifiers

extension Notification.Name {
    /// iCloud'dan resim indi: editörler eksik resimleri yeniden dener.
    static let writoImagesChanged = Notification.Name("o.writo.imagesChanged")
}

extension NSAttributedString.Key {
    /// Resim satırı (altyazı) işareti; değer, resim için ayrılan üst boşluk.
    static let writoImageLine = NSAttributedString.Key("o.writoImageLine")
}

// MARK: - Yükleyici

/// Resim dosyaları ImageIO ile okunur: boyut için yalnızca başlık, görüntü için ekrandaki piksel boyutunda
/// küçültülmüş bir kopya (Retina'da keskin, büyük fotoğraflarda bellek dostu). Çözme arka planda yapılır.
@MainActor
final class WritoImages {
    static let shared = WritoImages()

    private var sizes: [String: CGSize] = [:]
    private var primed: [String: Data] = [:]
    private var waiters: [String: [(CGImage) -> Void]] = [:]
    private let cache = NSCache<NSString, CGImage>()
    private let queue = DispatchQueue(label: "family-o.images", qos: .userInitiated, attributes: .concurrent)

    private init() {
        cache.totalCostLimit = 192 * 1024 * 1024
    }

    func url(for path: String) -> URL? {
        if path.hasPrefix("http://") || path.hasPrefix("https://") { return nil }
        if path.hasPrefix("file://") { return URL(string: path) }
        let decoded = path.removingPercentEncoding ?? path
        if decoded.hasPrefix("/") { return URL(fileURLWithPath: decoded) }
        if decoded.hasPrefix("~") { return URL(fileURLWithPath: (decoded as NSString).expandingTildeInPath) }
        return WritoStore.shared.imagesRoot.appendingPathComponent(decoded)
    }

    /// Yapıştırılan resim diske yazılırken de hemen görünsün diye veri bellekte tutulur.
    func prime(_ path: String, data: Data) {
        primed[path] = data
    }

    func unprime(_ path: String) {
        primed[path] = nil
    }

    private func source(for path: String) -> CGImageSource? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        if let data = primed[path] { return CGImageSourceCreateWithData(data as CFData, options) }
        guard let url = url(for: path) else { return nil }
        return CGImageSourceCreateWithURL(url as CFURL, options)
    }

    /// Doğal boyut (pt): piksel × 72 / DPI; EXIF yönü hesaba katılır. Yoksa nil (henüz inmemiş ya da bulunamadı).
    func naturalSize(for path: String) -> CGSize? {
        if let size = sizes[path] { return size }
        guard let source = source(for: path),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0 else { return nil }
        let dpi = (properties[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
        let scale = dpi > 0 ? 72 / dpi : 1
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let rotated = (5...8).contains(orientation)
        let size = CGSize(width: (rotated ? height : width) * scale, height: (rotated ? width : height) * scale)
        sizes[path] = size
        return size
    }

    /// En uzun kenarı en az `pixels` olan görüntü. Hazırsa döner; değilse arka planda üretilip `completion` çağrılır.
    /// İstekler 256 px'lik basamaklara yuvarlanır: pencereyi boyutlarken her pikselde yeniden çözülmez.
    func image(for path: String, pixels: Int, completion: @escaping (CGImage) -> Void) -> CGImage? {
        let bucket = max(256, ((pixels + 255) / 256) * 256)
        let key = "\(path)|\(bucket)"
        if let image = cache.object(forKey: key as NSString) { return image }
        if waiters[key] != nil {
            waiters[key]?.append(completion)
            return nil
        }
        guard let source = source(for: path) else { return nil }
        waiters[key] = [completion]
        nonisolated(unsafe) let unsafeSource = source
        queue.async {
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: bucket
            ] as CFDictionary
            let result = CGImageSourceCreateThumbnailAtIndex(unsafeSource, 0, options)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let images = WritoImages.shared
                    let callbacks = images.waiters.removeValue(forKey: key) ?? []
                    guard let result else { return }
                    images.cache.setObject(result, forKey: key as NSString, cost: result.bytesPerRow * result.height)
                    for callback in callbacks { callback(result) }
                }
            }
        }
        return nil
    }

    // MARK: İçe alma (yapıştırma, sürükle-bırak)

    struct Incoming {
        let data: Data
        let ext: String
    }

    /// Panodaki resimler: önce dosyalar (orijinal biçim ve kalite korunur), sonra ham görüntü (ekran görüntüsü,
    /// tarayıcıdan kopyalanan resim). Metin önceliklidir: panonun en iyi türü resim değilse metin yapıştırılır.
    static func incoming(from pasteboard: NSPasteboard) -> [Incoming] {
        var result: [Incoming] = []
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        for url in urls {
            guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image),
                  let data = try? Data(contentsOf: url) else { continue }
            result.append(Incoming(data: data, ext: url.pathExtension.lowercased()))
        }
        if !result.isEmpty || !urls.isEmpty { return result }

        guard let first = pasteboard.types?.first, let firstType = UTType(first.rawValue), firstType.conforms(to: .image) else { return [] }
        if let png = pasteboard.data(forType: .png) { return [Incoming(data: png, ext: "png")] }
        for (type, ext) in [(UTType.jpeg, "jpg"), (UTType.heic, "heic"), (UTType.gif, "gif"), (UTType.webP, "webp")] {
            if let data = pasteboard.data(forType: NSPasteboard.PasteboardType(type.identifier)) { return [Incoming(data: data, ext: ext)] }
        }
        // TIFF (çoğu uygulamanın ham görüntüsü) kayıpsız PNG olarak saklanır.
        if let tiff = pasteboard.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
            return [Incoming(data: png, ext: "png")]
        }
        return []
    }
}

// MARK: - Resim görünümü

/// Metin görünümünün içinde, resim satırının üstünde ayrılan boşluğa yerleşir (metinle birlikte kayar).
/// Sağ kenardan sürükleyerek boyutlanır; genişlik sütunun yüzdelerine yapışır ve Markdown'a yazılır.
final class WritoImageView: NSView {
    private(set) var image: MarkdownImage
    private(set) var paragraph: NSRange
    private(set) var natural: CGSize?
    weak var editor: EditorTextView?

    private let imageLayer = CALayer()
    private var loadedKey = ""
    private var resizing = false
    private var previewPercent: Int??
    private let label = NSTextField(labelWithString: "")
    private var tracking: NSTrackingArea?

    private static let handleWidth: CGFloat = 12

    init(image: MarkdownImage, paragraph: NSRange) {
        self.image = image
        self.paragraph = paragraph
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        imageLayer.contentsGravity = .resizeAspect
        imageLayer.cornerRadius = 4
        imageLayer.masksToBounds = true
        imageLayer.magnificationFilter = .linear
        imageLayer.minificationFilter = .trilinear
        layer?.addSublayer(imageLayer)

        label.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold)
        label.textColor = Ink.background
        label.alignment = .center
        label.wantsLayer = true
        label.layer?.backgroundColor = Ink.foreground.withAlphaComponent(0.82).cgColor
        label.layer?.cornerRadius = 5
        label.isHidden = true
        addSubview(label)
        setAccessibilityRole(.image)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func configure(image: MarkdownImage, paragraph: NSRange, natural: CGSize?, frame: NSRect) {
        let changedSource = image.path != self.image.path
        self.image = image
        self.paragraph = paragraph
        self.natural = natural
        setAccessibilityLabel(image.alt.isEmpty ? (image.path as NSString).lastPathComponent : image.alt)
        if self.frame != frame {
            self.frame = frame
        }
        if changedSource { loadedKey = "" }
        needsDisplay = natural == nil
        loadImage()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = bounds
        CATransaction.commit()
        loadImage()
        updateTracking()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        imageLayer.contentsScale = window?.backingScaleFactor ?? 2
        loadedKey = ""
        loadImage()
    }

    private func loadImage() {
        guard natural != nil, bounds.width > 1 else {
            imageLayer.contents = nil
            return
        }
        let scale = window?.backingScaleFactor ?? 2
        let pixels = Int((max(bounds.width, bounds.height) * scale).rounded(.up))
        let key = "\(image.path)|\(pixels)"
        guard key != loadedKey else { return }
        loadedKey = key
        let path = image.path
        if let cg = WritoImages.shared.image(for: path, pixels: pixels, completion: { [weak self] cg in
            guard let self, self.image.path == path else { return }
            self.show(cg)
        }) {
            show(cg)
        }
    }

    private func show(_ cg: CGImage) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contentsScale = window?.backingScaleFactor ?? 2
        imageLayer.contents = cg
        CATransaction.commit()
    }

    /// Bulunamayan ya da henüz inmemiş resim: ince çerçeve ve kısa açıklama.
    override func draw(_ dirtyRect: NSRect) {
        guard natural == nil else { return }
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        path.setLineDash([4, 4], count: 2, phase: 0)
        Ink.hairline.setStroke()
        path.lineWidth = 1
        path.stroke()
        let text = image.path.hasPrefix("http") ? "web images are not shown" : "image not found · \((image.path as NSString).lastPathComponent)"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: Ink.neutral
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2), withAttributes: attributes)
    }

    // MARK: Fare

    private var canEdit: Bool { editor?.isEditable == true && natural != nil }

    private func updateTracking() {
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .cursorUpdate], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    private func onHandle(_ event: NSEvent) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        return canEdit && point.x >= bounds.width - Self.handleWidth
    }

    override func cursorUpdate(with event: NSEvent) {
        (onHandle(event) ? NSCursor.resizeLeftRight : NSCursor.arrow).set()
    }

    override func mouseMoved(with event: NSEvent) {
        cursorUpdate(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        if !resizing { NSCursor.arrow.set() }
    }

    override func mouseDown(with event: NSEvent) {
        guard let editor else { return }
        if onHandle(event) {
            trackResize(from: event)
            return
        }
        if event.clickCount == 2 {
            editor.quickLook(image.path)
            return
        }
        // Tek tık: resmin Markdown satırını seçer (⌫ resmi kaldırır, ⌘C satırı kopyalar).
        editor.window?.makeFirstResponder(editor)
        editor.setSelectedRange(image.range)
    }

    /// Sürükleme döngüsü: genişlik merkezden simetrik değişir, sütun yüzdelerine yapışır, her yapışmada dokunsal geri bildirim.
    private func trackResize(from start: NSEvent) {
        guard let editor, let window, let natural else { return }
        let column = editor.imageColumnWidth
        let fitWidth = MarkdownImage.displaySize(natural: natural, column: column, widthPercent: nil, maxHeight: editor.imageMaxHeight).width
        let center = frame.midX
        resizing = true
        var current: Int?? = .some(image.widthPercent)
        while let event = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let x = editor.convert(event.locationInWindow, from: nil).x
            let width = min(max(60, abs(x - center) * 2), column)
            let snapped = MarkdownImage.snap(width: width, column: column, fitWidth: fitWidth)
            if current != .some(snapped) {
                current = .some(snapped)
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                editor.previewImageWidth(paragraph: paragraph, image: image, percent: snapped)
                showLabel(snapped.map { "\($0)%" } ?? "fit")
            }
            if event.type == .leftMouseUp { break }
        }
        resizing = false
        label.isHidden = true
        if case let .some(percent) = current, percent != image.widthPercent {
            editor.setImageWidth(image, percent: percent)
        } else {
            editor.refreshImages()
        }
    }

    private func showLabel(_ text: String) {
        label.stringValue = text
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 14, height: 20)
        label.frame = NSRect(x: bounds.width - size.width - 8, y: bounds.height - size.height - 8, width: size.width, height: size.height)
        label.isHidden = false
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let editor else { return nil }
        let image = self.image
        var entries: [MenuEntry] = []
        if canEdit {
            entries.append(.action("Sığdır", checked: image.widthPercent == nil) { editor.setImageWidth(image, percent: nil) })
            for percent in [25, 50, 75, 100] {
                entries.append(.action(percent == 100 ? "Tam Genişlik" : "%\(percent)", checked: image.widthPercent == percent) {
                    editor.setImageWidth(image, percent: percent)
                })
            }
            entries.append(.separator)
        }
        entries.append(.action("Quick Look", enabled: natural != nil) { editor.quickLook(image.path) })
        entries.append(.action("Finder'da Göster", enabled: natural != nil) {
            if let url = WritoImages.shared.url(for: image.path) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        })
        entries.append(.action("Resmi Kopyala", enabled: natural != nil) {
            guard let url = WritoImages.shared.url(for: image.path) else { return }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.writeObjects([url as NSURL])
            if let nsImage = NSImage(contentsOf: url) { pasteboard.writeObjects([nsImage]) }
        })
        return NativeMenu.build(entries)
    }
}

// MARK: - Editör: resim satırlarının yerleşimi

extension EditorTextView: QLPreviewPanelDataSource {
    static let imageTop: CGFloat = 10
    static let imageGap: CGFloat = 8

    /// Altyazı: resmin altında ortalanmış, küçük ve soluk Markdown satırı. Üst boşluk resmi taşır.
    static func captionAttributes(spacing: CGFloat) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.paragraphSpacingBefore = spacing
        style.paragraphSpacing = 18
        style.lineSpacing = 0
        return [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: Ink.faint,
            .paragraphStyle: style,
            .writoImageLine: spacing
        ]
    }

    /// Sığdır modunda resim yüksekliği sınırı: görünür alanın %80'i.
    var imageMaxHeight: CGFloat {
        guard let scroll = enclosingScrollView, scroll.contentSize.height > 100 else { return .greatestFiniteMagnitude }
        return (scroll.contentSize.height * 0.8).rounded()
    }

    var imageColumnWidth: CGFloat {
        guard let textContainer else { return 0 }
        return max(0, textContainer.size.width - 2 * textContainer.lineFragmentPadding)
    }

    /// Yazarken (senkron) ve boyut değişince çağrılır. Resmi olmayan notta tek bir hızlı arama yapar.
    func refreshImages() {
        guard let storage = textStorage, let layoutManager, let textContainer else { return }
        let text = string as NSString
        let images = MarkdownImage.scan(text)
        if images.isEmpty && !hasImageLines && imageViews.isEmpty { return }
        let column = imageColumnWidth
        guard column > 40 else { return }

        // 1) Biçim: resim satırları altyazı olur, artık resim olmayan satırlar normale döner.
        var items: [(image: MarkdownImage, paragraph: NSRange, natural: CGSize?, size: CGSize)] = []
        storage.beginEditing()
        for image in images {
            let paragraph = text.paragraphRange(for: image.range)
            let natural = WritoImages.shared.naturalSize(for: image.path)
            let size = natural.map { MarkdownImage.displaySize(natural: $0, column: column, widthPercent: image.widthPercent, maxHeight: imageMaxHeight) }
                ?? CGSize(width: (column * CGFloat(image.widthPercent ?? 100) / 100).rounded(), height: 120)
            let spacing = Self.imageTop + size.height + Self.imageGap
            let current = storage.attribute(.writoImageLine, at: paragraph.location, effectiveRange: nil) as? CGFloat
            if current != spacing {
                storage.setAttributes(Self.captionAttributes(spacing: spacing), range: paragraph)
            }
            items.append((image, paragraph, natural, size))
        }
        var stale: [NSRange] = []
        storage.enumerateAttribute(.writoImageLine, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard value != nil else { return }
            if !items.contains(where: { NSLocationInRange(range.location, $0.paragraph) }) { stale.append(range) }
        }
        for range in stale { storage.setAttributes(Self.baseAttributes, range: range) }
        storage.endEditing()
        hasImageLines = !items.isEmpty

        // 2) Görünümler: satırın üst boşluğuna, sütunda ortalanmış.
        if let last = items.last {
            layoutManager.ensureLayout(forCharacterRange: NSRange(location: 0, length: NSMaxRange(last.paragraph)))
        }
        let origin = textContainerOrigin
        for (index, item) in items.enumerated() {
            let glyph = layoutManager.glyphIndexForCharacter(at: item.paragraph.location)
            let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let frame = NSRect(
                x: (origin.x + textContainer.lineFragmentPadding + (column - item.size.width) / 2).rounded(),
                y: (origin.y + line.minY + Self.imageTop).rounded(),
                width: item.size.width,
                height: item.size.height
            )
            let view: WritoImageView
            if index < imageViews.count {
                view = imageViews[index]
            } else {
                view = WritoImageView(image: item.image, paragraph: item.paragraph)
                view.editor = self
                addSubview(view)
                imageViews.append(view)
            }
            view.configure(image: item.image, paragraph: item.paragraph, natural: item.natural, frame: frame)
        }
        while imageViews.count > items.count {
            imageViews.removeLast().removeFromSuperview()
        }
        updateImageDimming()
        updateTypingAttributesForCaret()
    }

    /// Yeni bir paragraf altyazı biçimini devralmasın: imleç resim satırında değilse normal yazı.
    func updateTypingAttributesForCaret() {
        guard hasImageLines || typingAttributes[.writoImageLine] != nil else { return }
        let text = string as NSString
        let location = min(selectedRange().location, text.length)
        let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
        let inImage = imageViews.contains { $0.paragraph.location == paragraph.location && paragraph.length > 0 }
        if inImage {
            if typingAttributes[.writoImageLine] == nil, let value = textStorage?.attributes(at: paragraph.location, effectiveRange: nil) {
                typingAttributes = value
            }
        } else if typingAttributes[.writoImageLine] != nil {
            typingAttributes = Self.baseAttributes
        }
    }

    /// Daktilo modunda etkin paragrafın dışındaki resimler de soluklaşır.
    func updateImageDimming() {
        let text = string as NSString
        let active = isTypewriter ? text.paragraphRange(for: selectedRange()).location : nil
        for view in imageViews {
            let alpha: CGFloat = active == nil || view.paragraph.location == active ? 1 : 0.3
            if view.alphaValue != alpha { view.alphaValue = alpha }
        }
    }

    func setNeedsImageRefresh() {
        guard !imageRefreshScheduled else { return }
        imageRefreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.imageRefreshScheduled = false
            self.refreshImages()
        }
    }

    /// Sürüklerken: yalnızca boşluk ve görünüm güncellenir (metin değişmez, geri alma kaydı yok).
    func previewImageWidth(paragraph: NSRange, image: MarkdownImage, percent: Int?) {
        guard let storage = textStorage, let natural = WritoImages.shared.naturalSize(for: image.path) else { return }
        let size = MarkdownImage.displaySize(natural: natural, column: imageColumnWidth, widthPercent: percent, maxHeight: imageMaxHeight)
        storage.beginEditing()
        storage.setAttributes(Self.captionAttributes(spacing: Self.imageTop + size.height + Self.imageGap), range: paragraph)
        storage.endEditing()
        let preview = MarkdownImage(range: image.range, alt: image.alt, path: image.path, widthPercent: percent)
        if let view = imageViews.first(where: { $0.paragraph.location == paragraph.location }), let layoutManager, let textContainer {
            layoutManager.ensureLayout(forCharacterRange: paragraph)
            let line = layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: paragraph.location), effectiveRange: nil)
            let column = imageColumnWidth
            let frame = NSRect(
                x: (textContainerOrigin.x + textContainer.lineFragmentPadding + (column - size.width) / 2).rounded(),
                y: (textContainerOrigin.y + line.minY + Self.imageTop).rounded(),
                width: size.width, height: size.height
            )
            view.configure(image: preview, paragraph: paragraph, natural: natural, frame: frame)
        }
    }

    /// Genişliği Markdown satırına yazar (geri alınabilir).
    func setImageWidth(_ image: MarkdownImage, percent: Int?) {
        let text = string as NSString
        guard NSMaxRange(image.range) <= text.length,
              MarkdownImage.scan(text.substring(with: image.range) as NSString).first?.path == image.path else { return }
        let line = MarkdownImage.markdown(alt: image.alt, path: image.path, widthPercent: percent)
        let selection = selectedRange()
        // Kendi geri alma adımı: önceki yazıyla birleşmesin (⌘Z yalnızca boyutu geri alır).
        breakUndoCoalescing()
        guard shouldChangeText(in: image.range, replacementString: line) else { return }
        replaceCharacters(in: image.range, with: line)
        didChangeText()
        undoManager?.setActionName("Resim Boyutu")
        breakUndoCoalescing()
        let delta = (line as NSString).length - image.range.length
        let location = selection.location > image.range.location ? max(image.range.location, selection.location + delta) : selection.location
        setSelectedRange(NSRange(location: min(location, (string as NSString).length), length: 0))
    }

    // MARK: Yapıştırma ve sürükle-bırak

    /// Resimleri images/ altına yazar ve her birini kendi satırına ekler. Resim yoksa false.
    @discardableResult
    func insertImages(from pasteboard: NSPasteboard, at range: NSRange) -> Bool {
        guard isEditable else { return false }
        let incoming = WritoImages.incoming(from: pasteboard)
        guard !incoming.isEmpty else { return false }
        var lines: [String] = []
        for item in incoming {
            let name = MarkdownImage.newFilename(ext: item.ext)
            let path = "images/\(name)"
            WritoImages.shared.prime(path, data: item.data)
            WritoStore.shared.saveImage(item.data, name: name)
            lines.append(MarkdownImage.markdown(alt: "", path: path, widthPercent: nil))
        }
        let text = string as NSString
        let target = NSRange(location: min(range.location, text.length), length: min(range.length, text.length - min(range.location, text.length)))
        var insertion = lines.joined(separator: "\n")
        if target.location > 0, text.character(at: target.location - 1) != 10 { insertion = "\n" + insertion }
        let end = NSMaxRange(target)
        if end >= text.length || text.character(at: end) != 10 { insertion += "\n" }
        breakUndoCoalescing()
        guard shouldChangeText(in: target, replacementString: insertion) else { return false }
        replaceCharacters(in: target, with: insertion)
        didChangeText()
        undoManager?.setActionName("Resim Ekle")
        breakUndoCoalescing()
        setSelectedRange(NSRange(location: target.location + (insertion as NSString).length, length: 0))
        updateTypingAttributesForCaret()
        scrollRangeToVisible(selectedRange())
        return true
    }

    // MARK: Quick Look

    func quickLook(_ path: String) {
        guard let url = WritoImages.shared.url(for: path), FileManager.default.fileExists(atPath: url.path) else { return }
        quickLookURL = url
        window?.makeFirstResponder(self)
        guard let panel = QLPreviewPanel.shared() else { return }
        if QLPreviewPanel.sharedPreviewPanelExists(), panel.isVisible {
            panel.reloadData()
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { quickLookURL != nil }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.reloadData()
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        quickLookURL = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { quickLookURL == nil ? 0 : 1 }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        quickLookURL as NSURL?
    }
}
