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
    /// Notlardaki resimler: Writo/images (bağlantılar `images/ad.png`, Writo köküne göre çözülür).
    public var imagesDir: URL { dir.appendingPathComponent("images", isDirectory: true) }
    private let useCloud: Bool
    private let fm = FileManager.default
    private var names: [UUID: (filename: String, archived: Bool)] = [:]
    private var custom: Set<String> = []
    private var prepared = false
    /// Yalnızca iCloud kuyruğunda kullanılır.
    private let ledger = SyncLedger(url: OPaths.localDir("o").appendingPathComponent("writo-sync.json"))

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
        if useCloud {
            let path = Self.cloudPath(entry.filename, archived: entry.archived)
            CloudMirror.shared.remove(path)
            CloudMirror.shared.run { [ledger] in ledger.update { $0[path] = nil } }
        }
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
        /// İki tarafta da son eşitlemeden sonra değişmiş: yerel kalır, bulut sürümü ayrı nota yazılır.
        public let isConflict: Bool
    }

    public struct CloudScan: Sendable {
        public let files: [CloudFile]
        /// Yalnızca iCloud'da olan, henüz Mac'e inmemiş notlar (indirme başlatıldı).
        public let pending: [String]
        /// Başka bir Mac'ten bu taramada inen resim sayısı.
        public var imagesPulled = 0
    }

    /// Resim dosyasını yazar (ioQueue) ve iCloud'a yansıtır. Adlar benzersizdir; resimler değişmez.
    public func saveImage(_ data: Data, name: String) {
        try? fm.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        let url = imagesDir.appendingPathComponent(name)
        guard (try? data.write(to: url, options: .atomic)) != nil, useCloud else { return }
        CloudMirror.shared.write(data, to: "writo/images/\(name)", date: OPaths.modificationDate(url))
    }

    /// Resimler var/yok üzerinden iki yönlü eşitlenir (iCloud kuyruğunda). İndirilen resim sayısını döndürür.
    static func syncImages(local: URL, cloud: URL) -> Int {
        let fm = FileManager.default
        let list: (URL) -> [URL] = { folder in
            ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
                .filter { !$0.hasDirectoryPath }
        }
        let cloudFiles = list(cloud)
        let localNames = Set(list(local).map(\.lastPathComponent))
        var pulled = 0
        for file in cloudFiles where !localNames.contains(file.lastPathComponent) {
            guard OPaths.isReadable(file), let data = try? Data(contentsOf: file) else { continue }
            try? fm.createDirectory(at: local, withIntermediateDirectories: true)
            if (try? data.write(to: local.appendingPathComponent(file.lastPathComponent), options: .atomic)) != nil { pulled += 1 }
        }
        let cloudNames = Set(cloudFiles.map(\.lastPathComponent))
        for file in list(local) where !cloudNames.contains(file.lastPathComponent) {
            if let data = try? Data(contentsOf: file) {
                CloudMirror.shared.write(data, to: "writo/images/\(file.lastPathComponent)", date: OPaths.modificationDate(file))
            }
        }
        return pulled
    }

    public struct CloudChange: Sendable {
        public let id: UUID
        public let isNew: Bool
        public let entry: Entry

        public init(id: UUID, isNew: Bool, entry: Entry) {
            self.id = id
            self.isNew = isNew
            self.entry = entry
        }
    }

    /// 1. adım (iCloud kuyruğunda, beklemeye dayanıklı). Her dosya için son eşitlenen içeriğin özeti tutulur:
    /// - yalnız bulut değiştiyse alınır, yalnız yerel değiştiyse buluta yollanır;
    /// - ikisi de değiştiyse yerel korunur ve bulut sürümü çakışma kopyası olarak gelir (hiçbir yazı kaybolmaz);
    /// - özet yoksa (ilk eşitleme) daha yeni olan kazanır.
    /// İndirilmemiş dosyalar için indirme başlatılır ve `pending` olarak bildirilir.
    public func scanCloud(_ completion: @escaping @Sendable (CloudScan) -> Void) {
        guard useCloud else { return completion(CloudScan(files: [], pending: [])) }
        let local = dir, localArchive = archiveDir, ledger = self.ledger
        CloudMirror.shared.run {
            ioQueue.sync {}
            guard let root = OPaths.cloudRoot else { return completion(CloudScan(files: [], pending: [])) }
            var pulled: [CloudFile] = []
            var pending: [String] = []
            var records: [String: String?] = [:]
            for archived in [false, true] {
                let localFolder = archived ? localArchive : local
                let cloudFolder = root.appendingPathComponent(archived ? "writo/.archive" : "writo", isDirectory: true)
                var cloudNames = Set<String>()
                for cloudFile in NoteVault.markdownFiles(in: cloudFolder) {
                    let name = cloudFile.lastPathComponent
                    let path = NoteVault.cloudPath(name, archived: archived)
                    cloudNames.insert(name)
                    let localURL = localFolder.appendingPathComponent(name)
                    let cloudDate = OPaths.modificationDate(cloudFile) ?? .distantPast
                    let localDate = OPaths.modificationDate(localURL)
                    let base = ledger.value(path)
                    if let localDate, abs(cloudDate.timeIntervalSince(localDate)) <= 1 {
                        if base == nil, let data = try? Data(contentsOf: localURL) { records[path] = contentDigest(data) }
                        continue
                    }
                    guard OPaths.isReadable(cloudFile), let cloudData = try? Data(contentsOf: cloudFile) else {
                        if localDate == nil, !archived { pending.append(name) }
                        continue
                    }
                    let cloudDigest = contentDigest(cloudData)
                    guard let localDate, let localData = try? Data(contentsOf: localURL) else {
                        pulled.append(CloudFile(filename: name, archived: archived, data: cloudData, date: cloudDate, isConflict: false))
                        records[path] = cloudDigest
                        continue
                    }
                    let localDigest = contentDigest(localData)
                    if localDigest == cloudDigest {
                        records[path] = localDigest
                        continue
                    }
                    switch NoteVault.resolve(base: base, local: localDigest, cloud: cloudDigest, localDate: localDate, cloudDate: cloudDate) {
                    case .pull:
                        pulled.append(CloudFile(filename: name, archived: archived, data: cloudData, date: cloudDate, isConflict: false))
                        records[path] = cloudDigest
                    case .push:
                        CloudMirror.shared.write(localData, to: path, date: localDate)
                        records[path] = localDigest
                    case .conflict:
                        pulled.append(CloudFile(filename: name, archived: archived, data: cloudData, date: cloudDate, isConflict: true))
                        CloudMirror.shared.write(localData, to: path, date: localDate)
                        records[path] = localDigest
                    }
                }
                for localFile in NoteVault.markdownFiles(in: localFolder) where !cloudNames.contains(localFile.lastPathComponent) {
                    if let data = try? Data(contentsOf: localFile) {
                        let path = NoteVault.cloudPath(localFile.lastPathComponent, archived: archived)
                        CloudMirror.shared.write(data, to: path, date: OPaths.modificationDate(localFile))
                        records[path] = contentDigest(data)
                    }
                }
            }
            ledger.update { map in
                for (path, digest) in records { map[path] = digest }
            }
            var scan = CloudScan(files: pulled, pending: pending.sorted())
            scan.imagesPulled = NoteVault.syncImages(local: local.appendingPathComponent("images", isDirectory: true),
                                                     cloud: root.appendingPathComponent("writo/images", isDirectory: true))
            completion(scan)
        }
    }

    enum Resolution { case pull, push, conflict }

    /// Eşitleme kararı (test edilebilir).
    static func resolve(base: String?, local: String, cloud: String, localDate: Date, cloudDate: Date) -> Resolution {
        guard let base else { return cloudDate > localDate ? .pull : .push }
        switch (local != base, cloud != base) {
        case (false, _): return .pull
        case (true, false): return .push
        case (true, true): return .conflict
        }
    }

    /// 2. adım (ioQueue): bulut sürümlerini yerele yazar ve kaydeder. Çakışmalar yeni dosyaya yazılır.
    public func apply(_ files: [CloudFile]) -> [CloudChange] {
        prepare()
        var changes: [CloudChange] = []
        for file in files {
            if file.isConflict {
                let content = String(decoding: file.data, as: UTF8.self)
                changes.append(CloudChange(id: UUID(), isNew: true, entry: createConflictCopy(content: content, of: file.filename, archived: file.archived)))
                continue
            }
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

    /// Başka bir Mac'teki sürümü yanına yeni not olarak yazar: "<ad>-cakisma-<tarih>.md" (ioQueue).
    public func createConflictCopy(content: String, of filename: String, archived: Bool) -> Entry {
        prepare()
        let stem = (filename as NSString).deletingPathExtension
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let name = uniqueName(base: "\(stem)-cakisma-\(formatter.string(from: Date()))", archived: archived)
        writeFile(content, filename: name, archived: archived)
        return register(url: folder(archived).appendingPathComponent(name), archived: archived)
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
        let url = folder(archived).appendingPathComponent(filename)
        guard (try? data.write(to: url, options: .atomic)) != nil, useCloud else { return }
        let path = Self.cloudPath(filename, archived: archived)
        let digest = contentDigest(data)
        CloudMirror.shared.write(data, to: path, date: OPaths.modificationDate(url))
        CloudMirror.shared.run { [ledger] in ledger.update { $0[path] = digest } }
    }

    private func move(_ filename: String, from archived: Bool, to target: String, toArchived: Bool) {
        let source = folder(archived).appendingPathComponent(filename)
        let destination = folder(toArchived).appendingPathComponent(target)
        if fm.fileExists(atPath: source.path) {
            try? fm.moveItem(at: source, to: destination)
        }
        if useCloud {
            let from = Self.cloudPath(filename, archived: archived), to = Self.cloudPath(target, archived: toArchived)
            CloudMirror.shared.move(from, to: to)
            CloudMirror.shared.run { [ledger] in
                ledger.update { map in
                    map[to] = map[from]
                    map[from] = nil
                }
            }
        }
    }

    private func saveCustom() {
        if let data = try? JSONEncoder().encode(custom.sorted()) {
            try? data.write(to: customFile, options: .atomic)
        }
    }
}

/// Her not dosyasının iki tarafta en son aynı olduğu içeriğin özeti. Yalnızca iCloud kuyruğunda kullanılır.
final class SyncLedger: @unchecked Sendable {
    private let url: URL
    private var map: [String: String]?

    init(url: URL) {
        self.url = url
    }

    private func loaded() -> [String: String] {
        if let map { return map }
        let value = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        map = value
        return value
    }

    func value(_ path: String) -> String? { loaded()[path] }

    func update(_ change: (inout [String: String]) -> Void) {
        var value = loaded()
        let before = value
        change(&value)
        guard value != before else { return }
        map = value
        if let data = try? JSONEncoder().encode(value) { try? data.write(to: url, options: .atomic) }
    }
}
