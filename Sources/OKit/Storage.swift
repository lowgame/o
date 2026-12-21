import Foundation

/// Yerel disk işleri bu seri kuyruktadır (hızlı). Ana thread ne diske ne iCloud'a bekler.
public let ioQueue = DispatchQueue(label: "family-o.io", qos: .utility)

public enum OPaths {
    /// Testler geçici bir klasöre yönlendirir; nil = gerçek kullanıcı klasörleri.
    public static var rootOverride: URL? = nil

    public static var appSupport: URL {
        if let root = rootOverride { return root.appendingPathComponent("local", isDirectory: true) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    /// ~/Library/Application Support/<name> (eski uygulamalarla aynı klasörler: veri olduğu gibi devralınır).
    public static func localDir(_ name: String) -> URL {
        let url = appSupport.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// iCloud Drive kökü. Yalnızca CloudMirror kuyruğunda kullanılır (iCloud erişimi bloklayabilir).
    static var cloudRoot: URL? {
        if let root = rootOverride { return cloudOverrideEnabled ? root.appendingPathComponent("cloud", isDirectory: true) : nil }
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Testlerde sahte bir "bulut" klasörü kullanmak için.
    public static var cloudOverrideEnabled = false

    /// Genişletilmiş öznitelik okumadan (getxattr iCloud'da bloklayabilir) değişiklik tarihi.
    static func modificationDate(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// iCloud dosyası diskte hazır mı? Değilse indirmeyi başlatır ve beklemez.
    static func isReadable(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]) else { return false }
        guard values.isUbiquitousItem == true, let status = values.ubiquitousItemDownloadingStatus else { return true }
        if status == .current || status == .downloaded { return true }
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        return false
    }
}

/// iCloud Drive yansıması: tüm iCloud işlemleri kendi seri kuyruğunda, sırayla ve en iyi çabayla yapılır.
/// iCloud takılırsa yalnızca bu kuyruk bekler; yerel kayıtlar ve arayüz etkilenmez.
public final class CloudMirror: @unchecked Sendable {
    public static let shared = CloudMirror()

    enum Operation {
        case write(String, Data)
        case move(String, String)
        case remove(String)
    }

    let queue = DispatchQueue(label: "family-o.cloud", qos: .utility)
    private let lock = NSLock()
    private var operations: [Operation] = []
    private var draining = false
    private var journal: [[String]] = []
    private var journalLoaded = false

    /// Taşıma/silme işlemleri yerel bir günlüğe yazılır: iCloud takılıyken uygulama kapanırsa
    /// sonraki açılışta yeniden oynatılır (arşivlenen not bulut kopyasından geri dönmesin diye).
    private var journalURL: URL { OPaths.localDir("o").appendingPathComponent("cloud-journal.json") }

    /// `path`: iCloud Drive köküne göre yol, ör. "writo/.archive/not.md".
    public func write(_ data: Data, to path: String) {
        enqueue(.write(path, data))
    }

    public func move(_ from: String, to: String) {
        enqueue(.move(from, to))
    }

    public func remove(_ path: String) {
        enqueue(.remove(path))
    }

    /// iCloud kuyruğunda iş çalıştırır (okuma/eşitleme).
    public func run(_ block: @escaping @Sendable () -> Void) {
        queue.async(execute: block)
    }

    /// Bekleyen yazımların bitmesini en fazla `timeout` kadar bekler (çıkışta).
    @discardableResult
    public func wait(timeout: TimeInterval) -> Bool {
        let semaphore = DispatchSemaphore(value: 0)
        queue.async { semaphore.signal() }
        return semaphore.wait(timeout: .now() + timeout) == .success
    }

    /// Önceki oturumdan kalan taşıma/silme işlemlerini kuyruğa alır (açılışta bir kez).
    public func resumeJournal() {
        lock.lock()
        defer { lock.unlock() }
        guard !journalLoaded else { return }
        journalLoaded = true
        guard let data = try? Data(contentsOf: journalURL),
              let saved = try? JSONDecoder().decode([[String]].self, from: data), !saved.isEmpty else { return }
        journal = saved
        let replay: [Operation] = saved.compactMap { entry in
            switch (entry.first, entry.count) {
            case ("move", 3): return .move(entry[1], entry[2])
            case ("remove", 2): return .remove(entry[1])
            default: return nil
            }
        }
        operations.insert(contentsOf: replay, at: 0)
        if !draining {
            draining = true
            queue.async { self.drain() }
        }
    }

    private func journalEntry(_ operation: Operation) -> [String]? {
        switch operation {
        case let .move(from, to): return ["move", from, to]
        case let .remove(path): return ["remove", path]
        case .write: return nil
        }
    }

    /// Kilit tutulurken çağrılır.
    private func persistJournal() {
        if let data = try? JSONEncoder().encode(journal) {
            try? data.write(to: journalURL, options: .atomic)
        }
    }

    private func enqueue(_ operation: Operation) {
        lock.lock()
        if let entry = journalEntry(operation) {
            journal.append(entry)
            persistJournal()
        }
        // Aynı dosyaya art arda yazımlar tek yazıma iner (yazarken iCloud'a her tuşta gitmez).
        if case let .write(path, data) = operation, case let .write(lastPath, _)? = operations.last, lastPath == path {
            operations[operations.count - 1] = .write(path, data)
        } else {
            operations.append(operation)
        }
        let start = !draining
        draining = true
        lock.unlock()
        if start { queue.async { self.drain() } }
    }

    private func drain() {
        while true {
            lock.lock()
            guard !operations.isEmpty else {
                draining = false
                lock.unlock()
                return
            }
            let operation = operations.removeFirst()
            lock.unlock()
            perform(operation)
            if let entry = journalEntry(operation) {
                lock.lock()
                if let index = journal.firstIndex(of: entry) {
                    journal.remove(at: index)
                    persistJournal()
                }
                lock.unlock()
            }
        }
    }

    private func perform(_ operation: Operation) {
        guard let root = OPaths.cloudRoot else { return }
        let fm = FileManager.default
        switch operation {
        case let .write(path, data):
            let url = root.appendingPathComponent(path)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        case let .move(from, to):
            let source = root.appendingPathComponent(from)
            let target = root.appendingPathComponent(to)
            guard fm.fileExists(atPath: source.path), !fm.fileExists(atPath: target.path) else { return }
            try? fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.moveItem(at: source, to: target)
        case let .remove(path):
            try? fm.removeItem(at: root.appendingPathComponent(path))
        }
    }
}

/// Yerel JSON + iCloud yansıması. Açılış yalnızca yerel kopyayı okur; iCloud arka planda karşılaştırılır.
public struct JSONFile<Value: Codable & Sendable>: Sendable {
    public let folder: String
    public let cloudFolder: String
    public let file: String

    public init(folder: String, file: String, cloudFolder: String? = nil) {
        self.folder = folder
        self.file = file
        self.cloudFolder = cloudFolder ?? folder
    }

    public var localURL: URL { OPaths.localDir(folder).appendingPathComponent(file) }
    private var cloudPath: String { "\(cloudFolder)/\(file)" }

    /// Yalnızca yerel dosya: ana thread'de güvenle çağrılabilir.
    public func load() -> Value? {
        guard let data = try? Data(contentsOf: localURL) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    /// iCloud kopyası yereldekinden yeniyse ana thread'de `apply` çağrılır; yerel daha yeniyse iCloud güncellenir.
    public func pullFromCloud(_ apply: @escaping @Sendable (Value) -> Void) {
        let local = localURL
        let path = cloudPath
        CloudMirror.shared.run {
            guard let root = OPaths.cloudRoot else { return }
            let cloud = root.appendingPathComponent(path)
            let localDate = OPaths.modificationDate(local)
            guard let cloudDate = OPaths.modificationDate(cloud) else {
                if localDate != nil, let data = try? Data(contentsOf: local) { CloudMirror.shared.write(data, to: path) }
                return
            }
            if let localDate, localDate.timeIntervalSince(cloudDate) >= -1 {
                if localDate.timeIntervalSince(cloudDate) > 1, let data = try? Data(contentsOf: local) {
                    CloudMirror.shared.write(data, to: path)
                }
                return
            }
            guard OPaths.isReadable(cloud), let data = try? Data(contentsOf: cloud),
                  let value = try? JSONDecoder().decode(Value.self, from: data) else { return }
            DispatchQueue.main.async { apply(value) }
        }
    }

    /// Kodlama çağıran thread'de (küçük veriler); yerel yazım ioQueue'da, iCloud yazımı yansıma kuyruğunda.
    public func save(_ value: Value) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        let folder = self.folder, file = self.file, path = cloudPath
        ioQueue.async {
            try? data.write(to: OPaths.localDir(folder).appendingPathComponent(file), options: .atomic)
            CloudMirror.shared.write(data, to: path)
        }
    }
}

/// Tek bir düz metin dosyası (ör. noto/noto.md): yerel kopya + iCloud yansıması, JSONFile ile aynı kurallar.
public struct TextFile: Sendable {
    public let folder: String
    public let file: String

    public init(folder: String, file: String) {
        self.folder = folder
        self.file = file
    }

    public var localURL: URL { OPaths.localDir(folder).appendingPathComponent(file) }
    private var cloudPath: String { "\(folder)/\(file)" }

    /// Yalnızca yerel dosya: ana thread'de güvenle çağrılabilir.
    public func load() -> String? {
        try? String(contentsOf: localURL, encoding: .utf8)
    }

    /// iCloud kopyası yereldekinden yeniyse ana thread'de `apply` çağrılır; yerel daha yeniyse iCloud güncellenir.
    public func pullFromCloud(_ apply: @escaping @Sendable (String) -> Void) {
        let local = localURL
        let path = cloudPath
        CloudMirror.shared.run {
            guard let root = OPaths.cloudRoot else { return }
            let cloud = root.appendingPathComponent(path)
            let localDate = OPaths.modificationDate(local)
            guard let cloudDate = OPaths.modificationDate(cloud) else {
                if localDate != nil, let data = try? Data(contentsOf: local) { CloudMirror.shared.write(data, to: path) }
                return
            }
            if let localDate, localDate.timeIntervalSince(cloudDate) >= -1 {
                if localDate.timeIntervalSince(cloudDate) > 1, let data = try? Data(contentsOf: local) {
                    CloudMirror.shared.write(data, to: path)
                }
                return
            }
            guard OPaths.isReadable(cloud), let text = try? String(contentsOf: cloud, encoding: .utf8) else { return }
            DispatchQueue.main.async { apply(text) }
        }
    }

    /// Yerel yazım ioQueue'da, iCloud yazımı yansıma kuyruğunda.
    public func save(_ text: String) {
        let data = Data(text.utf8)
        let folder = self.folder, file = self.file, path = cloudPath
        ioQueue.async {
            try? data.write(to: OPaths.localDir(folder).appendingPathComponent(file), options: .atomic)
            CloudMirror.shared.write(data, to: path)
        }
    }
}

/// Ana thread üzerinde basit erteleyici: art arda gelen kayıt isteklerini tek yazıma indirger.
public final class Debouncer {
    private var work: DispatchWorkItem?
    private var pending: (() -> Void)?
    private let delay: TimeInterval

    public init(delay: TimeInterval) {
        self.delay = delay
    }

    public func schedule(_ block: @escaping () -> Void) {
        pending = block
        work?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.fire() }
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// Bekleyen işi hemen çalıştırır.
    public func flush() {
        work?.cancel()
        fire()
    }

    public func cancel() {
        work?.cancel()
        work = nil
        pending = nil
    }

    public var isPending: Bool { pending != nil }

    private func fire() {
        let block = pending
        pending = nil
        work = nil
        block?()
    }
}
