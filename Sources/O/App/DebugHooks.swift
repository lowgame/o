import AppKit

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
