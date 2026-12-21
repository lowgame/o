import AppKit
import ImageIO
import OKit

/// Yalnızca `defaults write com.family-o.hub o.debug -bool true` açıkken etkin geliştirme kancaları:
/// ekran kaydı izni olmadan pencereleri PNG'ye çizer, writo'da yazma hızını ölçer.
/// Komut: DistributedNotification "family.o.debug", object = "show:doto" | "writo" | "close" | "snap:/yol.png" | "bench:/yol.txt"
@MainActor
enum DebugHooks {
    private static var token: NSObjectProtocol?

    static func install() {
        guard UserDefaults.standard.bool(forKey: "o.debug") else { return }
        NSLog("[o.debug] hooks installed")
        token = DistributedNotificationCenter.default().addObserver(forName: Notification.Name("family.o.debug"), object: nil, queue: .main) { note in
            let command = note.object as? String ?? ""
            MainActor.assumeIsolated { run(command) }
        }
    }

    private static func run(_ command: String) {
        NSLog("[o.debug] %@", command)
        let parts = command.split(separator: ":", maxSplits: 1).map(String.init)
        let argument = parts.count > 1 ? parts[1] : ""
        switch parts.first ?? "" {
        case "show":
            if let tab = HubTab.allCases.first(where: { $0.title == argument }) { Hub.shared.show(tab) } else { Hub.shared.show() }
        case "writo":
            Hub.shared.close()
            WritoWindow.shared.show()
        case "close":
            Hub.shared.close()
        case "snap":
            snapshot(to: argument)
        case "bench":
            bench(to: argument)
        case "pomo":
            PomoStore.shared.toggle()
        case "pomoreset":
            PomoStore.shared.reset()
        case "notocheck":
            notoCheck(to: argument)
        case "status":
            snapshotStatus(to: argument)
        case "imagecheck":
            imageCheck(in: argument)
        case "searchcheck":
            searchCheck(to: argument)
        case "bridgecheck":
            bridgeCheck(to: argument)
        case "hotkeycheck":
            hotKeyCheck(to: argument)
        case "state":
            state(to: argument)
        case "imagebench":
            imageBench(in: argument)
        case "cleannotes":
            cleanTestNotes()
        case "theme":
            if let mode = ThemeMode(rawValue: argument) { Settings.shared.theme = mode }
        default:
            break
        }
    }

    private static func snapshot(to path: String) {
        let window = Hub.shared.isOpen ? Hub.shared.panelWindow : NSApp.windows.first { $0.isVisible && !($0 is NSPanel) && $0.contentView != nil && $0.frame.width > 300 }
        guard let view = window?.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        // Arka plan bulanıklığı (behind-window) çizilemez: altına düz zemin koy.
        rep.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: view.bounds.size)
        image.lockFocus()
        (view.effectiveAppearance.isDark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.9, alpha: 1)).setFill()
        NSRect(origin: .zero, size: view.bounds.size).fill()
        rep.draw(in: NSRect(origin: .zero, size: view.bounds.size))
        image.unlockFocus()
        if let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }

    private static func imageViews(in view: NSView) -> [WritoImageView] {
        var result: [WritoImageView] = []
        for subview in view.subviews {
            if let image = subview as? WritoImageView { result.append(image) }
            result += imageViews(in: subview)
        }
        return result
    }

    /// Örnek resim: degrade, ızgara ve yazı (keskinliği görmek için ince çizgiler). `dpi` 144 = Retina ekran görüntüsü.
    private static func sampleImage(width: Int, height: Int, dpi: CGFloat, label: String, jpeg: Bool = false) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: CGFloat(width) * 72 / dpi, height: CGFloat(height) * 72 / dpi)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let size = rep.size
        NSGradient(starting: NSColor(white: 0.18, alpha: 1), ending: NSColor(white: 0.62, alpha: 1))?.draw(in: NSRect(origin: .zero, size: size), angle: 35)
        NSColor(white: 1, alpha: 0.35).setStroke()
        let grid = NSBezierPath()
        var x: CGFloat = 0
        while x < size.width { grid.move(to: NSPoint(x: x, y: 0)); grid.line(to: NSPoint(x: x, y: size.height)); x += 24 }
        var y: CGFloat = 0
        while y < size.height { grid.move(to: NSPoint(x: 0, y: y)); grid.line(to: NSPoint(x: size.width, y: y)); y += 24 }
        grid.lineWidth = 0.5
        grid.stroke()
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: min(size.width, size.height) / 6, weight: .bold), .foregroundColor: NSColor.white]
        let text = label as NSString
        let textSize = text.size(withAttributes: attributes)
        text.draw(at: NSPoint(x: (size.width - textSize.width) / 2, y: (size.height - textSize.height) / 2), withAttributes: attributes)
        NSGraphicsContext.restoreGraphicsState()
        if jpeg { return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])! }
        return rep.representation(using: .png, properties: [:])!
    }

    /// Resim desteğini uçtan uca dener: geçici notta yapıştırma (ham PNG ve dosya), genişlik ayarı, farklı pencere
    /// boyutları, daktilo modu. Her aşamada ekran görüntüsü ve ölçüler; sonunda not ve resimler (iCloud dahil) silinir.
    private static func imageCheck(in directory: String) {
        let store = WritoStore.shared
        let previous = store.selected?.id
        if store.isViewingArchive { store.toggleArchiveView() }
        WritoWindow.shared.show()
        store.createNote(title: "o resim testi")
        guard let id = store.selected?.id, let window = NSApp.windows.first(where: { $0.title == "writo" }) else { return }
        let originalFrame = window.frame
        var report: [String] = []
        let folder = URL(fileURLWithPath: directory)
        let jpegURL = folder.appendingPathComponent("portre.jpg")
        try? sampleImage(width: 1200, height: 1600, dpi: 72, label: "portre", jpeg: true).write(to: jpegURL)
        window.setFrame(NSRect(x: originalFrame.minX, y: originalFrame.minY, width: 960, height: 640), display: true)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            MainActor.assumeIsolated {
                guard let textView = findTextView(in: window.contentView) as? EditorTextView else { return }
                window.makeFirstResponder(textView)
                textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
                textView.insertText("Ekran görüntüsü (Retina, 2880×1800 px):\n", replacementRange: textView.selectedRange())
                let board = NSPasteboard(name: NSPasteboard.Name("o.debug.images"))
                board.clearContents()
                board.setData(sampleImage(width: 2880, height: 1800, dpi: 144, label: "2880×1800"), forType: .png)
                textView.insertImages(from: board, at: textView.selectedRange())
                textView.insertText("Küçük simge (160×90 px, büyütülmemeli):\n", replacementRange: textView.selectedRange())
                board.clearContents()
                board.setData(sampleImage(width: 160, height: 90, dpi: 72, label: "160"), forType: .png)
                textView.insertImages(from: board, at: textView.selectedRange())
                textView.insertText("Finder'dan dosya (1200×1600 JPEG):\n", replacementRange: textView.selectedRange())
                board.clearContents()
                board.writeObjects([jpegURL as NSURL])
                textView.insertImages(from: board, at: textView.selectedRange())
                textView.insertText("Son satır.", replacementRange: textView.selectedRange())

                let measure: (String) -> Void = { stage in
                    textView.refreshImages()
                    let scale = window.backingScaleFactor
                    report.append("[\(stage)] pencere \(Int(window.frame.width))×\(Int(window.frame.height)), sütun \(Int(textView.imageColumnWidth)) pt, ölçek \(scale)")
                    for view in imageViews(in: textView) {
                        let cg = view.layer?.sublayers?.first?.contents.map { $0 as! CGImage }
                        let pixels = cg.map { "\($0.width)×\($0.height) px" } ?? "yok"
                        let natural = view.natural.map { "\(Int($0.width))×\(Int($0.height))" } ?? "-"
                        let needed = Int((view.frame.width * scale).rounded())
                        // Keskin: ekranın gerektirdiği kadar piksel ya da kaynağın tamamı (daha fazlası yok).
                        let source = WritoImages.shared.url(for: view.image.path).flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
                        let sourceWidth = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
                            .flatMap { ($0[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue } ?? 0
                        let sharp = cg.map { $0.width >= min(needed, sourceWidth) - 1 } ?? false
                        report.append("  \((view.image.path as NSString).lastPathComponent): görünüm \(Int(view.frame.width))×\(Int(view.frame.height)) pt @x\(Int(view.frame.minX)), doğal \(natural) pt, katman \(pixels), genişlik \(view.image.widthPercent.map { "\($0)%" } ?? "sığdır"), keskin: \(sharp)")
                    }
                }
                let widths: () -> String = {
                    MarkdownImage.scan(store.content(of: id) as NSString).map { $0.widthPercent.map { "\($0)%" } ?? "sığdır" }.joined(separator: ", ")
                }
                let steps: [(String, () -> Void)] = [
                    ("1-960", {}),
                    ("2-yuzde50", {
                        if let first = textView.imageViews.first { textView.setImageWidth(first.image, percent: 50) }
                    }),
                    ("3-geri-al", {
                        let viewWidths = { MarkdownImage.scan(textView.string as NSString).map { $0.widthPercent.map { "\($0)%" } ?? "sığdır" }.joined(separator: ", ") }
                        let manager = textView.undoManager
                        report.append("[3 öncesi] görünüm: \(viewWidths()) | dosya: \(widths()) | sıradaki geri alma: \(manager?.undoActionName ?? "-") | grup derinliği \(manager?.groupingLevel ?? -1)")
                        manager?.undo()
                        report.append("[⌘Z] görünüm: \(viewWidths()) | dosya: \(widths()) | sıradaki: \(manager?.undoActionName ?? "-")")
                        manager?.undo()
                        report.append("[2. ⌘Z] görünüm: \(viewWidths()) | dosya: \(widths())")
                        manager?.redo()
                        manager?.redo()
                        report.append("[2× ⇧⌘Z] görünüm: \(viewWidths()) | dosya: \(widths())")
                    }),
                    ("4-genis", { window.setFrame(NSRect(x: originalFrame.minX, y: originalFrame.minY, width: 1480, height: 940), display: true) }),
                    ("5-dar", { window.setFrame(NSRect(x: originalFrame.minX, y: originalFrame.minY, width: 700, height: 560), display: true) }),
                    ("6-daktilo", {
                        window.setFrame(NSRect(x: originalFrame.minX, y: originalFrame.minY, width: 960, height: 640), display: true)
                        Settings.shared.typewriter = true
                        textView.setSelectedRange(NSRange(location: 3, length: 0))
                    })
                ]
                @MainActor func run(_ index: Int) {
                    guard index < steps.count else {
                        Settings.shared.typewriter = false
                        let markdown = store.content(of: id)
                        report.append("[markdown]\n" + markdown)
                        let names = MarkdownImage.scan(markdown as NSString).map { ($0.path as NSString).lastPathComponent }
                        let images = store.imagesRoot.appendingPathComponent("images")
                        report.append("[diskte] " + names.map { "\($0): \(FileManager.default.fileExists(atPath: images.appendingPathComponent($0).path))" }.joined(separator: ", "))
                        // Temizlik: not ve bu testte oluşan resimler (yerel + iCloud).
                        store.discardForever(id)
                        if let previous { store.select(previous) }
                        // Yalnızca bu test notunun bağladığı resimler silinir (aynı anda yapıştırılan başka resimlere dokunulmaz).
                        let created = Set(names)
                        for name in created {
                            try? FileManager.default.removeItem(at: images.appendingPathComponent(name))
                            CloudMirror.shared.remove("writo/images/\(name)")
                        }
                        report.append("[temizlik] silinen resim: \(created.count)")
                        window.setFrame(originalFrame, display: true)
                        try? report.joined(separator: "\n").write(toFile: directory + "/imagecheck.txt", atomically: true, encoding: .utf8)
                        return
                    }
                    steps[index].1()
                    if !Settings.shared.typewriter { textView.scroll(.zero) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                        MainActor.assumeIsolated {
                            measure(steps[index].0)
                            snapshot(to: directory + "/img-\(steps[index].0).png")
                            run(index + 1)
                        }
                    }
                }
                run(0)
            }
        }
    }

    /// Ekran dışı bir pencerede (kullanıcının writo'suna dokunmadan) ~30.000 karakterlik metinde, resimsiz ve
    /// 3 resimli, 400 tuşun ana iş parçacığı süresini ölçer. Resimler geçici klasörde, mutlak yolla bağlanır.
    private static func imageBench(in directory: String) {
        let folder = URL(fileURLWithPath: directory)
        let paths = (0..<3).map { folder.appendingPathComponent("bench-\($0).png").path }
        for (index, path) in paths.enumerated() {
            try? sampleImage(width: [2880, 1200, 640][index], height: [1800, 1600, 480][index], dpi: index == 0 ? 144 : 72, label: "\(index)").write(to: URL(fileURLWithPath: path))
        }
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 960, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scroll = EditorScrollView(frame: NSRect(x: 0, y: 0, width: 960, height: 700))
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(containerSize: NSSize(width: 960, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        let textView = EditorTextView(frame: NSRect(x: 0, y: 0, width: 960, height: 700), textContainer: container)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.typingAttributes = EditorTextView.baseAttributes
        textView.defaultParagraphStyle = EditorTextView.paragraph
        scroll.documentView = textView
        scroll.editor = textView
        window.contentView = scroll
        window.orderBack(nil)
        window.alphaValue = 0

        func run(images: Bool) -> String {
            let paragraph = String(repeating: "Uzun bir paragraf, düzyazı ve noktalama. ", count: 12) + "\n\n"
            var text = String(repeating: paragraph, count: 60)
            if images {
                // Resimler metnin başına, ortasına ve sonuna yakın.
                let lines = paths.map { "![](\($0))\n" }
                text = lines[0] + text
                let middle = text.index(text.startIndex, offsetBy: text.count / 2)
                let lineStart = text[..<middle].lastIndex(of: "\n").map { text.index(after: $0) } ?? middle
                text.insert(contentsOf: lines[1], at: lineStart)
                text += lines[2]
            }
            textView.string = text
            textView.refreshImages()
            textView.displayIfNeeded()
            textView.setSelectedRange(NSRange(location: (textView.string as NSString).length / 2 + 7, length: 0))
            let sample = Array("Hızlı yazım testi, kelimeler ve boşluklar. ")
            var timings: [Double] = []
            for index in 0..<400 {
                let start = CFAbsoluteTimeGetCurrent()
                textView.insertText(String(sample[index % sample.count]), replacementRange: textView.selectedRange())
                textView.refreshImages()  // textDidChange'de olduğu gibi
                textView.displayIfNeeded()
                timings.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
            }
            let sorted = timings.sorted()
            return String(format: "%@: ortalama %.3f ms, medyan %.3f ms, p95 %.3f ms, en kötü %.3f ms, %d karakter, %d resim görünümü",
                          images ? "3 resimli" : "resimsiz", timings.reduce(0, +) / Double(timings.count), sorted[sorted.count / 2],
                          sorted[Int(Double(sorted.count) * 0.95)], sorted.last ?? 0, (textView.string as NSString).length, textView.imageViews.count)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            MainActor.assumeIsolated {
                let plain = run(images: false)
                let withImages = run(images: true)
                window.orderOut(nil)
                window.close()
                for path in paths { try? FileManager.default.removeItem(atPath: path) }
                try? [plain, withImages].joined(separator: "\n").write(toFile: directory + "/imagebench.txt", atomically: true, encoding: .utf8)
            }
        }
    }

    /// ⌘K: geçici bir görev ve noto/writo dışı veriyle arama; sonuçları ve paneli kaydeder.
    private static func searchCheck(to path: String) {
        DotoStore.shared.addTask("zqx arama testi", isRepeat: false, dueInDays: 1)
        Hub.shared.showSearch()
        HubSearch.shared.query = "ZQX arama"
        var lines = ["arama açık: \(Hub.shared.isSearching), panel yüksekliği \(Int(Hub.shared.panelWindow?.frame.height ?? 0))"]
        lines += HubSearch.shared.hits.map { "\($0.kind.label) | \($0.title) | \($0.detail) | puan \($0.score)" }
        HubSearch.shared.query = "zqx arama"
        lines.append("küçük harf ile sonuç: \(HubSearch.shared.hits.count)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            MainActor.assumeIsolated {
                snapshot(to: (path as NSString).deletingPathExtension + ".png")
                HubSearch.shared.openSelected()
                lines.append("enter sonrası: arama \(Hub.shared.isSearching), sekme \(Hub.shared.tab.title)")
                if let task = DotoStore.shared.tasks.first(where: { $0.title == "zqx arama testi" }) {
                    DotoStore.shared.delete(task.id)
                    DotoStore.shared.purge(task.id)
                }
                lines.append("temizlik: kalan zqx görevi \(DotoStore.shared.tasks.filter { $0.title.hasPrefix("zqx") }.count)")
                try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
            }
        }
    }

    /// noto satırı → doto görevi, geri alma, pomo'yu göreve bağlama ve odak süresi. Sonunda her şey eski hâline döner.
    private static func bridgeCheck(to path: String) {
        let noto = NotoStore.shared
        let saved = noto.text
        var lines: [String] = []
        noto.replaceAll("ilk satır\n- [ ] zqx köprü görevi\nson satır")
        Hub.shared.show(.noto)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            MainActor.assumeIsolated {
                guard let textView = Hub.shared.panelWindow?.firstResponder as? NSTextView else {
                    lines.append("noto editörü odakta değil")
                    try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
                    return
                }
                textView.setSelectedRange(NSRange(location: 14, length: 0))
                noto.sendLinesToDoto(textView)
                let task = DotoStore.shared.tasks.first { $0.title == "zqx köprü görevi" }
                lines.append("görev oluştu: \(task != nil), noto şimdi: \(noto.text.debugDescription)")
                textView.undoManager?.undo()
                lines.append("⌘Z sonrası noto: \(noto.text.debugDescription)")
                noto.replaceAll(saved)
                guard let task else { return }
                PomoStore.shared.focus(on: task)
                lines.append("pomo çalışıyor: \(PomoStore.shared.isRunning), bağlı görev: \(PomoStore.shared.focusTask?.title ?? "-"), sekme: \(Hub.shared.tab.title)")
                DotoStore.shared.addFocus(task.id, seconds: 1500)
                Hub.shared.tab = .doto
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    MainActor.assumeIsolated {
                        snapshot(to: (path as NSString).deletingPathExtension + "-doto.png")
                        Hub.shared.tab = .pomo
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            MainActor.assumeIsolated {
                                snapshot(to: (path as NSString).deletingPathExtension + "-pomo.png")
                                lines.append("görevin odak süresi: \(DotoStore.shared.task(task.id)?.focusSeconds ?? 0) sn")
                                PomoStore.shared.reset()
                                DotoStore.shared.delete(task.id)
                                DotoStore.shared.purge(task.id)
                                lines.append("silinince bağ koptu: \(PomoStore.shared.focusTask == nil), pomo boşta: \(PomoStore.shared.isIdle)")
                                lines.append("noto geri yüklendi: \(noto.text == saved)")
                                Hub.shared.close()
                                try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
                            }
                        }
                    }
                }
            }
        }
    }

    /// Kısayolların kaydı ve yeniden kaydetme akışı (sahte tuş olayıyla); sonunda varsayılanlara döner.
    private static func hotKeyCheck(to path: String) {
        let center = HotKeyCenter.shared
        var lines = HotKeyAction.allCases.map { "\($0.title): \(center.display($0))" }
        lines.append("kaydedilemeyen: \(center.unavailable.map(\.title))")
        center.beginRecording(.noto)
        lines.append("kayıt modu: \(center.recording?.title ?? "-"), panel açık: \(Hub.shared.isOpen)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            MainActor.assumeIsolated {
                snapshot(to: (path as NSString).deletingPathExtension + ".png")
                if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .option], timestamp: 0, windowNumber: 0, context: nil, characters: "j", charactersIgnoringModifiers: "j", isARepeat: false, keyCode: 38) {
                    center.record(event)
                }
                lines.append("yeni noto kısayolu: \(center.display(.noto)), kayıt bitti: \(center.recording == nil)")
                center.resetDefaults()
                lines.append("varsayılana dönünce: \(center.display(.noto))")
                Hub.shared.close()
                try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
            }
        }
    }

    /// Canlı iCloud testinde okunacak durum.
    private static func state(to path: String) {
        let writo = WritoStore.shared
        let lines = [
            "noto: \(NotoStore.shared.text.debugDescription)",
            "writo zqx notları: \(writo.metas.filter { $0.filename.hasPrefix("zqx") }.map(\.filename))",
            "writo bekleyen: \(writo.cloudPending.count)"
        ]
        try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    /// writo'da adı zqx ile başlayan (canlı test) notları kalıcı siler.
    static func cleanTestNotes() {
        let writo = WritoStore.shared
        for meta in writo.metas where meta.filename.hasPrefix("zqx") { writo.discardForever(meta.id) }
    }

    /// Geçici bir writo notu açar, ~30.000 karakterlik metin koyar, 400 tuş yazıp her tuşun ana iş parçacığı
    /// süresini ölçer, sonra notu kalıcı olarak siler. Kullanıcı notlarına dokunmaz.
    private static func bench(to path: String) {
        let store = WritoStore.shared
        let previous = store.selected?.id
        if store.isViewingArchive { store.toggleArchiveView() }
        store.createNote(title: "o benchmark")
        guard let id = store.selected?.id else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            MainActor.assumeIsolated {
                guard let window = NSApp.windows.first(where: { $0.title == "writo" }),
                      let textView = findTextView(in: window.contentView) else {
                    try? "editör bulunamadı".write(toFile: path, atomically: true, encoding: .utf8)
                    store.discardForever(id)
                    return
                }
                window.makeFirstResponder(textView)
                let paragraph = String(repeating: "Uzun bir paragraf, düzyazı ve noktalama. ", count: 12) + "\n\n"
                textView.insertText(String(repeating: paragraph, count: 60), replacementRange: textView.selectedRange())
                let sample = Array("Hızlı yazım testi, kelimeler ve boşluklar. ")
                var timings: [Double] = []
                for index in 0..<400 {
                    let start = CFAbsoluteTimeGetCurrent()
                    textView.insertText(String(sample[index % sample.count]), replacementRange: textView.selectedRange())
                    textView.displayIfNeeded()
                    timings.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
                }
                let length = (textView.string as NSString).length
                store.discardForever(id)
                if let previous { store.select(previous) }
                let sorted = timings.sorted()
                let report = String(format: "tuş sayısı: %d\nortalama: %.3f ms\nmedyan: %.3f ms\np95: %.3f ms\nen kötü: %.3f ms\nbelge: %d karakter\n",
                                    timings.count,
                                    timings.reduce(0, +) / Double(timings.count),
                                    sorted[sorted.count / 2],
                                    sorted[Int(Double(sorted.count) * 0.95)],
                                    sorted.last ?? 0,
                                    length)
                try? report.write(toFile: path, atomically: true, encoding: .utf8)
            }
        }
    }

    private static func snapshotStatus(to path: String) {
        guard let window = NSApp.windows.first(where: { $0.className.contains("StatusBar") }), let view = window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// noto → writo aktarımını uçtan uca dener; sonra test notunu siler ve noto'nun eski metnini geri koyar.
    private static func notoCheck(to path: String) {
        let noto = NotoStore.shared
        let writo = WritoStore.shared
        let saved = noto.text
        let before = Set(writo.metas.map(\.id))
        noto.update("o aktarım testi\n\nikinci satır")
        noto.sendToWrito()
        let created = writo.metas.filter { !before.contains($0.id) }
        var lines = [
            "yeni writo notu: \(created.count)",
            "başlık: \(created.first?.title ?? "-")",
            "içerik: \(created.first.map { writo.content(of: $0.id).debugDescription } ?? "-")",
            "seçili not yeni not mu: \(writo.selectedID == created.first?.id)",
            "noto boşaldı mı: \(noto.text.isEmpty) (kelime \(noto.words))"
        ]
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            MainActor.assumeIsolated {
                if let id = created.first?.id {
                    lines.append("diskteki dosya: \(writo.metas.first { $0.id == id }?.filename ?? "-")")
                    writo.discardForever(id)
                }
                noto.update(saved)
                lines.append("noto geri yüklendi: \(noto.text == saved)")
                try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
            }
        }
    }

    private static func findTextView(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        if let textView = view as? EditorTextView { return textView }
        for sub in view.subviews {
            if let found = findTextView(in: sub) { return found }
        }
        return nil
    }
}
