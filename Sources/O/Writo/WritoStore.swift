import AppKit
import Observation
import OKit

/// Kenar çubuğu için hafif not özeti. İçerik burada tutulmaz: yazarken liste yeniden çizilmez.
struct WritoMeta: Identifiable, Equatable {
    let id: UUID
    var filename: String
    var title: String
    var isCustom: Bool
    let createdAt: Date
    var isArchived: Bool

    /// Başka bir Mac'le aynı anda düzenlenince yanına açılan kopya.
    var isConflictCopy: Bool { filename.contains("-cakisma-") }

    var displayTitle: String {
        if isCustom {
            let name = filename.hasSuffix(".md") ? String(filename.dropLast(3)) : filename
            if !name.isEmpty { return name }
        }
        return title.isEmpty ? "—" : title
    }
}

@MainActor
@Observable
final class WritoStore {
    static let shared = WritoStore()

    private(set) var isLoaded = false
    private(set) var metas: [WritoMeta] = []
    private(set) var filtered: [WritoMeta] = []
    private(set) var selectedID: UUID?
    private(set) var isViewingArchive = false
    var sidebarVisible = true
    /// Markdown önizlemesi açık mı (pencere başına tek durum; yeni not her zaman yazma modunda açılır).
    var previewing = false
    var searchFocusToken = 0
    var editorFocusToken = 0
    private(set) var hud: HUDKind?

    /// Kenar çubuğundaki arama metni (filtre hemen, editör vurgusu kısa gecikmeyle güncellenir).
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            refilter()
            highlightDebouncer.schedule { WritoStore.shared.highlightQuery = WritoStore.shared.query }
        }
    }
    private(set) var highlightQuery = ""

    // Aktif not istatistikleri (her tuşta yalnızca bunlar değişir).
    private(set) var activeChars = 0
    private(set) var activeWords = 0
    private(set) var activeParagraphs = 0
    private(set) var totalChars = 0
    private(set) var totalWords = 0
    var scrollPercent = 0

    @ObservationIgnored private var contents: [UUID: String] = [:]
    @ObservationIgnored private var counts: [UUID: (chars: Int, words: Int)] = [:]
    @ObservationIgnored private var dirty: Set<UUID> = []
    @ObservationIgnored private var undoStack: [UUID] = []
    @ObservationIgnored private var sidebarBeforeTypewriter = true
    @ObservationIgnored private let vault = NoteVault()
    @ObservationIgnored private let saver = Debouncer(delay: 0.5)
    @ObservationIgnored private let highlightDebouncer = Debouncer(delay: 0.15)
    @ObservationIgnored private var hudTask: DispatchWorkItem?
    @ObservationIgnored private var loadStarted = false
    /// Yalnızca iCloud'da olan, henüz inmemiş notların dosya adları.
    var cloudPending: [String] = []
    /// writo henüz yüklenmemişken gelen dış notlar (ör. noto'dan); yükleme bitince eklenir.
    @ObservationIgnored private var pendingImports: [String] = []

    private init() {}

    var selected: WritoMeta? { metas.first { $0.id == selectedID } }
    var archivedCount: Int { metas.lazy.filter(\.isArchived).count }

    func content(of id: UUID) -> String { contents[id] ?? "" }

    // MARK: Yükleme (ana iş parçacığını bloklamaz)

    func load() {
        guard !loadStarted else { return }
        loadStarted = true
        let vault = self.vault
        ioQueue.async {
            let entries = vault.loadAll()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    WritoStore.shared.apply(entries)
                    WritoStore.shared.reconcileCloud()
                }
            }
        }
    }

    private func apply(_ entries: [NoteVault.Entry]) {
        var metas: [WritoMeta] = []
        for entry in entries {
            contents[entry.id] = entry.content
            counts[entry.id] = (WritoText.charCount(entry.content), WritoText.wordCount(entry.content))
            metas.append(WritoMeta(id: entry.id, filename: entry.filename, title: WritoText.title(of: entry.content), isCustom: entry.isCustom, createdAt: entry.createdAt, isArchived: entry.isArchived))
        }
        self.metas = metas.sorted { $0.createdAt > $1.createdAt }
        recountTotals()
        isLoaded = true
        refilter()
        select(filtered.first?.id)
        let imports = pendingImports
        pendingImports.removeAll()
        for content in imports { createNote(content: content) }
        DotoStore.shared.moveNotesToWrito()
    }

    /// iCloud'daki daha yeni sürümleri alır, yereli buluta yollar. Düzenlenmekte olan not ezilmez.
    func reconcileCloud() {
        guard loadStarted else { return }
        let vault = self.vault
        vault.scanCloud { scan in
            let pending = scan.pending
            let images = scan.imagesPulled
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let store = WritoStore.shared
                    if store.cloudPending != pending { store.cloudPending = pending }
                    if images > 0 { NotificationCenter.default.post(name: .writoImagesChanged, object: nil) }
                }
            }
            guard !scan.files.isEmpty else { return }
            ioQueue.async {
                let changes = vault.apply(scan.files)
                guard !changes.isEmpty else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { WritoStore.shared.merge(changes) }
                }
            }
        }
    }

    private func keepAsConflict(_ entry: NoteVault.Entry) {
        let vault = self.vault
        ioQueue.async {
            let copy = vault.createConflictCopy(content: entry.content, of: entry.filename, archived: entry.isArchived)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { WritoStore.shared.merge([NoteVault.CloudChange(id: copy.id, isNew: true, entry: copy)]) }
            }
        }
    }

    private func merge(_ changes: [NoteVault.CloudChange]) {
        var reloadActive = false
        for change in changes {
            let entry = change.entry
            if dirty.contains(entry.id), !change.isNew {
                // Bu notta kaydedilmemiş yazı var: o kalır, diğer Mac'in sürümü yanına ayrı not olur.
                keepAsConflict(entry)
                continue
            }
            contents[entry.id] = entry.content
            counts[entry.id] = (WritoText.charCount(entry.content), WritoText.wordCount(entry.content))
            let meta = WritoMeta(id: entry.id, filename: entry.filename, title: WritoText.title(of: entry.content), isCustom: entry.isCustom, createdAt: entry.createdAt, isArchived: entry.isArchived)
            if let index = metas.firstIndex(where: { $0.id == entry.id }) {
                metas[index] = meta
            } else {
                metas.append(meta)
            }
            if entry.id == selectedID { reloadActive = true }
        }
        metas.sort { $0.createdAt > $1.createdAt }
        recountTotals()
        refilter()
        if reloadActive {
            let id = selectedID
            selectedID = nil
            select(id)
        } else if selectedID == nil {
            select(filtered.first?.id)
        }
    }

    // MARK: Seçim ve düzenleme

    func select(_ id: UUID?) {
        flushActive()
        selectedID = id
        updateActiveStats()
        scrollPercent = 0
    }

    /// Editörden her tuşta çağrılır: yalnızca aktif notun sayaçları ve (değiştiyse) başlığı güncellenir.
    func editorChanged(_ id: UUID, _ text: String) {
        guard id == selectedID, let index = metas.firstIndex(where: { $0.id == id }), !metas[index].isArchived else { return }
        contents[id] = text
        dirty.insert(id)
        let old = counts[id] ?? (0, 0)
        let chars = WritoText.charCount(text)
        let words = WritoText.wordCount(text)
        counts[id] = (chars, words)
        totalChars += chars - old.chars
        totalWords += words - old.words
        activeChars = chars
        activeWords = words
        if Settings.shared.typewriterUses < 3 { activeParagraphs = Self.paragraphs(text) }
        let title = WritoText.title(of: text)
        if metas[index].title != title { update(id) { $0.title = title } }
        saver.schedule { WritoStore.shared.flushActive() }
    }

    /// Bekleyen kaydı arka plan kuyruğuna yollar; dosya adı değiştiyse listeyi günceller.
    func flushActive() {
        saver.cancel()
        guard !dirty.isEmpty else { return }
        let pending = dirty.map { ($0, contents[$0] ?? "") }
        dirty.removeAll()
        let vault = self.vault
        ioQueue.async {
            var renamed: [(UUID, String)] = []
            for (id, text) in pending {
                let before = vault.filename(for: id)
                if let after = vault.save(id: id, content: text), after != before { renamed.append((id, after)) }
            }
            guard !renamed.isEmpty else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { WritoStore.shared.applyRenames(renamed) }
            }
        }
        if !query.isEmpty { refilter() }
    }

    private func applyRenames(_ renamed: [(UUID, String)]) {
        for (id, filename) in renamed where metas.first(where: { $0.id == id })?.filename != filename {
            update(id) { $0.filename = filename }
        }
    }

    /// Hem tüm listede hem görünen listede aynı notu günceller (yeniden filtrelemeden).
    private func update(_ id: UUID, _ change: (inout WritoMeta) -> Void) {
        if let index = metas.firstIndex(where: { $0.id == id }) { change(&metas[index]) }
        if let index = filtered.firstIndex(where: { $0.id == id }) { change(&filtered[index]) }
    }

    // MARK: Notlar

    /// Başka bir modülden (noto) gelen metni yeni not yapar; writo yüklenmediyse yüklenince ekler.
    func importNote(_ content: String) {
        guard isLoaded else {
            pendingImports.append(content)
            load()
            return
        }
        createNote(content: content)
    }

    /// Aynı metne (baş/son boşluklar hariç) sahip bir not zaten var mı (arşiv dahil).
    func containsNote(withText text: String) -> Bool {
        let target = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return contents.values.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines) == target }
    }

    func createNote(title: String? = nil, content initial: String? = nil, select shouldSelect: Bool = true) {
        flushActive()
        let id = UUID()
        var content = initial ?? ""
        if content.isEmpty, let title, !title.isEmpty { content = "\(title)\n\n" }
        contents[id] = content
        counts[id] = (WritoText.charCount(content), WritoText.wordCount(content))
        let base = WritoText.slug(WritoText.title(of: content)) + ".md"
        metas.insert(WritoMeta(id: id, filename: base, title: WritoText.title(of: content), isCustom: false, createdAt: Date(), isArchived: false), at: 0)
        recountTotals()
        if shouldSelect {
            if isViewingArchive { isViewingArchive = false }
            query = ""
        }
        refilter()
        let vault = self.vault
        ioQueue.async {
            let filename = vault.create(id: id, content: content)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { WritoStore.shared.applyRenames([(id, filename)]) }
            }
        }
        guard shouldSelect else { return }
        previewing = false
        select(id)
        editorFocusToken += 1
    }

    /// Aramada Enter: eşleşen ilk notu açar, yoksa bu başlıkla yeni not oluşturur.
    func searchOrNew() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let match = filtered.first {
            select(match.id)
            editorFocusToken += 1
        } else {
            createNote(title: trimmed)
        }
    }

    func rename(to raw: String) {
        guard let id = selectedID else { return }
        flushActive()
        let vault = self.vault
        ioQueue.async {
            guard let filename = vault.rename(id: id, to: raw) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    WritoStore.shared.update(id) {
                        $0.filename = filename
                        $0.isCustom = true
                    }
                }
            }
        }
    }

    func archiveSelected() {
        guard let id = selectedID, let index = metas.firstIndex(where: { $0.id == id }), !metas[index].isArchived else { return }
        flushActive()
        setArchived(id, true)
        undoStack.append(id)
        select(filtered.first?.id)
    }

    func restore(_ id: UUID) {
        guard let index = metas.firstIndex(where: { $0.id == id }), metas[index].isArchived else { return }
        setArchived(id, false)
        undoStack.removeAll { $0 == id }
        if isViewingArchive, let next = filtered.first {
            select(next.id)
        } else {
            isViewingArchive = false
            refilter()
            select(id)
        }
    }

    func restoreSelected() {
        if let id = selectedID { restore(id) }
    }

    func undoArchive() {
        if let last = undoStack.popLast() {
            restore(last)
        } else if isViewingArchive, let id = selectedID {
            restore(id)
        }
    }

    func deleteSelectedForever() {
        guard let id = selectedID, metas.first(where: { $0.id == id })?.isArchived == true else { return }
        discardForever(id)
    }

    /// Notu dosyasıyla birlikte kalıcı olarak kaldırır (bekleyen kaydı önce yazar, sonra siler).
    func discardForever(_ id: UUID) {
        guard let index = metas.firstIndex(where: { $0.id == id }) else { return }
        flushActive()
        metas.remove(at: index)
        contents[id] = nil
        counts[id] = nil
        undoStack.removeAll { $0 == id }
        recountTotals()
        refilter()
        let vault = self.vault
        ioQueue.async { vault.delete(id: id) }
        if selectedID == id {
            selectedID = nil
            select(filtered.first?.id)
        }
    }

    private func setArchived(_ id: UUID, _ archived: Bool) {
        update(id) { $0.isArchived = archived }
        refilter()
        let vault = self.vault
        ioQueue.async {
            guard let filename = vault.setArchived(id: id, archived) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { WritoStore.shared.applyRenames([(id, filename)]) }
            }
        }
    }

    // MARK: Görünüm

    /// Resimlerin göreli yollarının çözüldüğü kök (Writo klasörü).
    var imagesRoot: URL { vault.dir }

    /// Yapıştırılan/bırakılan resmi images/ altına yazar; editör veriyi zaten bellekte tutuyor.
    func saveImage(_ data: Data, name: String) {
        let vault = self.vault
        ioQueue.async {
            vault.saveImage(data, name: name)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { WritoImages.shared.unprime("images/\(name)") }
            }
        }
    }

    /// ⌘K'dan: notu açar (arşivdeyse arşiv görünümüne geçer) ve aranan kelimeleri editörde vurgular.
    func reveal(_ id: UUID, highlighting words: String) {
        load()
        guard let meta = metas.first(where: { $0.id == id }) else { return }
        flushActive()
        if meta.isArchived != isViewingArchive { isViewingArchive = meta.isArchived }
        query = ""
        refilter()
        select(id)
        highlightDebouncer.cancel()
        highlightQuery = words
    }

    func toggleArchiveView() {
        flushActive()
        isViewingArchive.toggle()
        refilter()
        select(filtered.first?.id)
    }

    func toggleSidebar() {
        sidebarVisible.toggle()
    }

    func togglePreview() {
        guard selected != nil || previewing else { return }
        previewing.toggle()
        if !previewing { editorFocusToken += 1 }
    }

    func toggleTypewriter() {
        let settings = Settings.shared
        if settings.typewriter {
            settings.typewriter = false
            if sidebarBeforeTypewriter { sidebarVisible = true }
        } else {
            sidebarBeforeTypewriter = sidebarVisible
            settings.typewriter = true
            sidebarVisible = false
            if settings.typewriterUses < 3 { settings.typewriterUses += 1 }
        }
    }

    func focusSearch() {
        if !sidebarVisible { sidebarVisible = true }
        searchFocusToken += 1
    }

    func saveToCloud() {
        flushActive()
        reconcileCloud()
        flash(.saved)
    }

    func flash(_ kind: HUDKind) {
        hudTask?.cancel()
        hud = kind
        let task = DispatchWorkItem { MainActor.assumeIsolated { WritoStore.shared.hud = nil } }
        hudTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: task)
    }

    // MARK: Yardımcılar

    private func refilter() {
        let source = metas.filter { $0.isArchived == isViewingArchive }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = trimmed.isEmpty ? source : source.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(trimmed) || (contents[$0.id] ?? "").localizedCaseInsensitiveContains(trimmed)
        }
        if result != filtered { filtered = result }
    }

    private func updateActiveStats() {
        guard let id = selectedID else {
            activeChars = 0
            activeWords = 0
            activeParagraphs = 0
            return
        }
        let count = counts[id] ?? (0, 0)
        activeChars = count.chars
        activeWords = count.words
        activeParagraphs = Self.paragraphs(contents[id] ?? "")
    }

    private func recountTotals() {
        totalChars = counts.values.reduce(0) { $0 + $1.chars }
        totalWords = counts.values.reduce(0) { $0 + $1.words }
    }

    private static func paragraphs(_ text: String) -> Int {
        var count = 0
        text.enumerateLines { line, stop in
            if !line.trimmingCharacters(in: .whitespaces).isEmpty { count += 1 }
            if count > 3 { stop = true }
        }
        return count
    }

    static let numberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter
    }()

    static func format(_ value: Int) -> String {
        numberFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// Uygulama kapanırken: bekleyen her şeyi eşzamanlı yaz.
    func flushForTermination() {
        flushActive()
    }
}
