import Foundation

public enum WritoText {
    /// İlk dolu satır, baştaki # işaretleri atılmış hali (ilk 10 satıra bakar).
    public static func title(of text: String) -> String {
        let ns = text as NSString
        var index = 0
        var lines = 0
        while index < ns.length, lines < 10 {
            let lineRange = ns.lineRange(for: NSRange(location: index, length: 0))
            var line = Substring(ns.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines))
            if !line.isEmpty {
                while line.first == "#" { line = line.dropFirst() }
                return line.trimmingCharacters(in: .whitespaces)
            }
            index = NSMaxRange(lineRange)
            lines += 1
        }
        return ""
    }

    /// Eski writo ile aynı dosya adı kuralı (Türkçe harf dönüşümü, en fazla 20 karakter).
    public static func slug(_ title: String, now: Date = Date()) -> String {
        let lowered = title
            .replacingOccurrences(of: "İ", with: "i")
            .replacingOccurrences(of: "I", with: "i")
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var mapped = ""
        for scalar in lowered.unicodeScalars {
            switch scalar {
            case "ı": mapped += "i"
            case "\u{0307}": continue
            case "ğ": mapped += "g"
            case "ü": mapped += "u"
            case "ş": mapped += "s"
            case "ö": mapped += "o"
            case "ç": mapped += "c"
            default: mapped.unicodeScalars.append(scalar)
            }
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        var result = ""
        var lastWasDash = false
        for scalar in mapped.unicodeScalars where allowed.contains(scalar) {
            let isDash = scalar == " " || scalar == "-"
            if isDash {
                if !lastWasDash { result += "-" }
            } else {
                result.unicodeScalars.append(scalar)
            }
            lastWasDash = isDash
        }
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if result.count > 20 {
            result = String(result.prefix(20)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        }
        return result.isEmpty ? "not-\(Int(now.timeIntervalSince1970))" : result
    }

    public static func wordCount(_ text: String) -> Int {
        var count = 0
        var inWord = false
        for byte in text.utf8 {
            if byte == 32 || byte == 10 || byte == 13 || byte == 9 {
                inWord = false
            } else if !inWord {
                inWord = true
                count += 1
            }
        }
        return count
    }

    public static func charCount(_ text: String) -> Int {
        text.utf16.count
    }

    /// Kullanıcı adlandırması için yol enjeksiyonuna karşı temizlik.
    public static func sanitizedFilename(_ raw: String) -> String? {
        var name = raw
            .replacingOccurrences(of: "..", with: "")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if name.lowercased().hasSuffix(".md") { name = String(name.dropLast(3)) }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: ".-").union(.whitespaces))
        return name.isEmpty ? nil : name + ".md"
    }
}

/// writo'nun not kasası: ~/Library/Application Support/Writo/*.md ve .archive/.
/// Dosya adlarının tek sahibi budur; tüm metotlar ioQueue üzerinde çağrılır.
/// iCloud Drive/writo yalnızca CloudMirror kuyruğundan, beklenmeden yansıtılır.
public final class NoteVault: @unchecked Sendable {
    public struct Entry: Sendable {
        public let id: UUID
        public let filename: String
        public let content: String
        public let createdAt: Date
        public let isArchived: Bool
        public let isCustom: Bool
    }

    public let dir: URL
    public let archiveDir: URL
    private let useCloud: Bool
    private let fm = FileManager.default
    private var names: [UUID: (filename: String, archived: Bool)] = [:]
    private var custom: Set<String> = []
    private var prepared = false

    /// Ana thread'de oluşturulabilir: disk erişimi ilk ioQueue çağrısına kadar ertelenir.
    public init(dir: URL? = nil, useCloud: Bool = true) {
        self.dir = dir ?? OPaths.localDir("Writo")
        self.archiveDir = self.dir.appendingPathComponent(".archive", isDirectory: true)
        self.useCloud = useCloud
    }

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        try? fm.createDirectory(at: archiveDir, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: customFile), let list = try? JSONDecoder().decode([String].self, from: data) {
            custom = Set(list)
        }
    }

    private var customFile: URL { dir.appendingPathComponent(".custom_filenames.json") }
    private func folder(_ archived: Bool) -> URL { archived ? archiveDir : dir }
    private static func cloudPath(_ filename: String, archived: Bool) -> String {
        archived ? "writo/.archive/\(filename)" : "writo/\(filename)"
    }

    public func filename(for id: UUID) -> String? { names[id]?.filename }

    // MARK: Okuma

    public func loadAll() -> [Entry] {
        prepare()
        var entries: [Entry] = []
        for archived in [false, true] {
            for url in Self.markdownFiles(in: folder(archived)) {
                entries.append(register(url: url, archived: archived))
            }
        }
        return entries
    }

    private func register(url: URL, archived: Bool, id: UUID = UUID()) -> Entry {
        let filename = url.lastPathComponent
        let content = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let values = try? url.resourceValues(forKeys: [.creationDateKey])
        names[id] = (filename, archived)
        return Entry(id: id, filename: filename, content: content, createdAt: values?.creationDate ?? Date(), isArchived: archived, isCustom: custom.contains(filename))
    }

    static func markdownFiles(in directory: URL) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
        return urls.filter { $0.pathExtension.lowercased() == "md" }
    }

    // MARK: Yazma

    /// Yeni not dosyası oluşturur; benzersiz dosya adını döndürür.
    @discardableResult
    public func create(id: UUID, content: String) -> String {
        prepare()
        let base = WritoText.slug(WritoText.title(of: content))
        let filename = uniqueName(base: base, archived: false)
        names[id] = (filename, false)
        writeFile(content, filename: filename, archived: false)
        return filename
    }

    /// Kaydeder; özel adı yoksa dosya adını başlığa göre günceller. Güncel dosya adını döndürür.
    @discardableResult
    public func save(id: UUID, content: String) -> String? {
        prepare()
        guard var entry = names[id] else { return nil }
        let title = WritoText.title(of: content)
        // Başlıksız not zaten "not-…" adını taşıyorsa her kayıtta yeniden adlandırma (eski sürümdeki hata).
        let keepUntitled = title.isEmpty && entry.filename.hasPrefix("not-")
        if !custom.contains(entry.filename), !keepUntitled {
            let expected = WritoText.slug(title) + ".md"
            if expected != entry.filename, !fm.fileExists(atPath: folder(entry.archived).appendingPathComponent(expected).path) {
                move(entry.filename, from: entry.archived, to: expected, toArchived: entry.archived)
                entry.filename = expected
                names[id] = entry
            }
        }
        writeFile(content, filename: entry.filename, archived: entry.archived)
        return entry.filename
    }

    /// Kullanıcı adlandırması. Çakışma varsa mevcut adı korur.
    @discardableResult
    public func rename(id: UUID, to raw: String) -> String? {
        prepare()
        guard var entry = names[id], let target = WritoText.sanitizedFilename(raw) else { return names[id]?.filename }
        if target != entry.filename {
            if fm.fileExists(atPath: folder(entry.archived).appendingPathComponent(target).path) { return entry.filename }
            move(entry.filename, from: entry.archived, to: target, toArchived: entry.archived)
        }
        custom.remove(entry.filename)
        custom.insert(target)
        saveCustom()
        entry.filename = target
        names[id] = entry
        return target
    }

    /// Arşive taşır ya da arşivden geri getirir (tahribatsız; çakışmada ad sonuna ek alır).
    @discardableResult
    public func setArchived(id: UUID, _ archived: Bool) -> String? {
        prepare()
        guard var entry = names[id], entry.archived != archived else { return names[id]?.filename }
        var target = entry.filename
        if fm.fileExists(atPath: folder(archived).appendingPathComponent(target).path) {
            let stem = (target as NSString).deletingPathExtension
            target = uniqueName(base: stem, archived: archived)
        }
        move(entry.filename, from: entry.archived, to: target, toArchived: archived)
        if custom.remove(entry.filename) != nil {
            custom.insert(target)
            saveCustom()
        }
        entry = (target, archived)
        names[id] = entry
        return target
    }

    /// Kalıcı silme (yalnızca arşivden çağrılır).
    public func delete(id: UUID) {
        guard let entry = names[id] else { return }
        try? fm.removeItem(at: folder(entry.archived).appendingPathComponent(entry.filename))
        if useCloud { CloudMirror.shared.remove(Self.cloudPath(entry.filename, archived: entry.archived)) }
        if custom.remove(entry.filename) != nil { saveCustom() }
        names[id] = nil
    }

    // MARK: iCloud

    /// iCloud'da yereldekinden yeni (ve diske inmiş) bir not dosyası.
    public struct CloudFile: Sendable {
        public let filename: String
        public let archived: Bool
        public let data: Data
        public let date: Date
    }

    public struct CloudChange: Sendable {
        public let id: UUID
        public let isNew: Bool
        public let entry: Entry
    }

    /// 1. adım (iCloud kuyruğunda, beklemeye dayanıklı): daha yeni bulut dosyalarını okur, yerelde daha yeni
    /// olanları buluta yollar. İndirilmemiş dosyalar için indirmeyi başlatır ve atlar.
    public func scanCloud(_ completion: @escaping @Sendable ([CloudFile]) -> Void) {
        guard useCloud else { return completion([]) }
        let local = dir, localArchive = archiveDir
        CloudMirror.shared.run {
            guard let root = OPaths.cloudRoot else { return completion([]) }
            var pulled: [CloudFile] = []
            for archived in [false, true] {
                let localFolder = archived ? localArchive : local
                let cloudFolder = root.appendingPathComponent(archived ? "writo/.archive" : "writo", isDirectory: true)
                var cloudNames = Set<String>()
                for cloudFile in NoteVault.markdownFiles(in: cloudFolder) {
                    let name = cloudFile.lastPathComponent
                    cloudNames.insert(name)
                    let cloudDate = OPaths.modificationDate(cloudFile) ?? .distantPast
                    let localDate = OPaths.modificationDate(localFolder.appendingPathComponent(name))
                    if let localDate, cloudDate.timeIntervalSince(localDate) <= 1 {
                        if localDate.timeIntervalSince(cloudDate) > 1, let data = try? Data(contentsOf: localFolder.appendingPathComponent(name)) {
                            CloudMirror.shared.write(data, to: NoteVault.cloudPath(name, archived: archived))
                        }
                        continue
                    }
                    guard OPaths.isReadable(cloudFile), let data = try? Data(contentsOf: cloudFile) else { continue }
                    pulled.append(CloudFile(filename: name, archived: archived, data: data, date: cloudDate))
                }
                for localFile in NoteVault.markdownFiles(in: localFolder) where !cloudNames.contains(localFile.lastPathComponent) {
                    if let data = try? Data(contentsOf: localFile) {
                        CloudMirror.shared.write(data, to: NoteVault.cloudPath(localFile.lastPathComponent, archived: archived))
                    }
                }
            }
            completion(pulled)
        }
    }

    /// 2. adım (ioQueue): okunan bulut dosyalarını yerele yazar, değişen/yeni notları döndürür.
    public func apply(_ files: [CloudFile]) -> [CloudChange] {
        prepare()
        var changes: [CloudChange] = []
        for file in files {
            let url = folder(file.archived).appendingPathComponent(file.filename)
            if let localDate = OPaths.modificationDate(url), localDate.timeIntervalSince(file.date) >= -1 { continue }
            guard (try? file.data.write(to: url, options: .atomic)) != nil else { continue }
            try? fm.setAttributes([.modificationDate: file.date], ofItemAtPath: url.path)
            let existing = names.first { $0.value.filename == file.filename && $0.value.archived == file.archived }?.key
            let entry = register(url: url, archived: file.archived, id: existing ?? UUID())
            changes.append(CloudChange(id: entry.id, isNew: existing == nil, entry: entry))
        }
        return changes
    }

    // MARK: Yardımcılar

    private func uniqueName(base: String, archived: Bool) -> String {
        let directory = folder(archived)
        var candidate = base + ".md"
        var suffix = 2
        while fm.fileExists(atPath: directory.appendingPathComponent(candidate).path)
                || names.values.contains(where: { $0.filename == candidate && $0.archived == archived }) {
            candidate = "\(base)-\(suffix).md"
            suffix += 1
        }
        return candidate
    }

    private func writeFile(_ content: String, filename: String, archived: Bool) {
        let data = Data(content.utf8)
        try? data.write(to: folder(archived).appendingPathComponent(filename), options: .atomic)
        if useCloud { CloudMirror.shared.write(data, to: Self.cloudPath(filename, archived: archived)) }
    }

    private func move(_ filename: String, from archived: Bool, to target: String, toArchived: Bool) {
        let source = folder(archived).appendingPathComponent(filename)
        let destination = folder(toArchived).appendingPathComponent(target)
        if fm.fileExists(atPath: source.path) {
            try? fm.moveItem(at: source, to: destination)
        }
        if useCloud { CloudMirror.shared.move(Self.cloudPath(filename, archived: archived), to: Self.cloudPath(target, archived: toArchived)) }
    }

    private func saveCustom() {
        if let data = try? JSONEncoder().encode(custom.sorted()) {
            try? data.write(to: customFile, options: .atomic)
        }
    }
}
