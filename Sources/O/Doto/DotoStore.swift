import AppKit
import Observation
import OKit
import UniformTypeIdentifiers

@MainActor
@Observable
final class DotoStore {
    static let shared = DotoStore()

    enum Section { case tasks, history }

    var section: Section = .tasks
    private(set) var tasks: [TaskItem] = []
    private(set) var ordered: [TaskItem] = []
    private(set) var deleted: [TaskItem] = []
    var copiedFeedback = false

    @ObservationIgnored private let tasksFile = JSONFile<[TaskItem]>(folder: "doto", file: "tasks.json")
    @ObservationIgnored private let historyFile = JSONFile<[TaskItem]>(folder: "doto", file: "history.json")
    /// Eski doto notları: artık yazılmaz (yedek olarak kalır), yalnızca bir kez writo'ya taşınır.
    @ObservationIgnored private let notesFile = JSONFile<[NoteItem]>(folder: "doto", file: "notes.json")
    @ObservationIgnored private let tasksSaver = Debouncer(delay: 0.3)
    @ObservationIgnored private let historySaver = Debouncer(delay: 0.3)
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// Açılıştan beri yerel değişiklik sayısı: iCloud'dan gelen veri yalnızca dokunulmamışsa uygulanır.
    @ObservationIgnored private var edits = 0

    private init() {}

    func start() {
        tasks = tasksFile.load() ?? []
        deleted = historyFile.load() ?? []
        resetRepeating()
        reorder()
        syncFromCloud()

        let reset: @Sendable (Notification) -> Void = { _ in
            MainActor.assumeIsolated { DotoStore.shared.resetRepeating() }
        }
        observers.append(NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main, using: reset))
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: reset))

        // Son tarih hatırlatmaları (eski doto kaldırıldığında onunkiler de gider): ileri tarihli olanları yeniden kur.
        for task in tasks where !task.isCompleted && (task.deadline ?? .distantPast) > Date().addingTimeInterval(6 * 3600) {
            scheduleReminders(task)
        }
    }

    /// Açılışta ve iCloud'da doto değiştiğinde. Karşılaştırma sürerken yerel bir değişiklik olursa yerel kalır.
    func syncFromCloud() {
        let snapshot = edits
        tasksFile.pullFromCloud { value in
            MainActor.assumeIsolated {
                let store = DotoStore.shared
                guard store.edits == snapshot, !store.tasksSaver.isPending else { return false }
                if value != store.tasks {
                    store.tasks = value
                    store.resetRepeating()
                    store.reorder()
                }
                return true
            }
        }
        historyFile.pullFromCloud { value in
            MainActor.assumeIsolated {
                let store = DotoStore.shared
                guard store.edits == snapshot, !store.historySaver.isPending else { return false }
                if value != store.deleted { store.deleted = value }
                return true
            }
        }
    }

    // MARK: Notların writo'ya taşınması (bir kez)

    private static let notesMovedKey = "o.dotoNotesMovedToWrito"

    /// writo yüklendikten sonra çağrılır. Boş olmayan doto notları writo'da yeni not olur; aynı metin zaten
    /// writo'daysa atlanır. notes.json silinmez. iCloud'daki daha yeni kopya da gelirse onun notları da eklenir.
    func moveNotesToWrito() {
        guard !UserDefaults.standard.bool(forKey: Self.notesMovedKey) else { return }
        importToWrito(notesFile.load() ?? [])
        UserDefaults.standard.set(true, forKey: Self.notesMovedKey)
        notesFile.pullFromCloud { value in
            MainActor.assumeIsolated {
                DotoStore.shared.importToWrito(value)
                return false
            }
        }
    }

    private func importToWrito(_ notes: [NoteItem]) {
        let writo = WritoStore.shared
        for note in notes.sorted(by: { $0.createdAt < $1.createdAt }) {
            guard let text = DotoLogic.writoText(for: note), !writo.containsNote(withText: text) else { continue }
            writo.createNote(content: text, select: false)
        }
    }

    // MARK: Görevler

    func addTask(_ rawTitle: String, isRepeat: Bool, dueInDays: Int?) {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var due: Date?
        if !isRepeat, let days = dueInDays, let date = Calendar.current.date(byAdding: .day, value: days, to: Date()) {
            due = Calendar.current.startOfDay(for: date)
        }
        let task = TaskItem(title: title, isRepeat: isRepeat, dueDate: due)
        tasks.insert(task, at: 0)
        reorder()
        scheduleReminders(task)
        saveTasks()
    }

    func toggle(_ id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].isCompleted.toggle()
        tasks[index].completedAt = tasks[index].isCompleted ? Date() : nil
        if tasks[index].isCompleted {
            cancelReminders(id)
            PomoStore.shared.taskFinished(id)
        } else {
            scheduleReminders(tasks[index])
        }
        reorder()
        saveTasks()
    }

    /// pomo'da bu göreve bağlı bir odak oturumu tamamlandı.
    func addFocus(_ id: UUID, seconds: TimeInterval) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].focusSeconds = (tasks[index].focusSeconds ?? 0) + seconds
        reorder()
        saveTasks()
    }

    func task(_ id: UUID) -> TaskItem? { tasks.first { $0.id == id } }

    /// Silme geri alınabilir: görev geçmişe taşınır.
    func delete(_ id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        PomoStore.shared.taskFinished(id)
        deleted.insert(tasks.remove(at: index), at: 0)
        cancelReminders(id)
        reorder()
        saveTasks()
        saveHistory()
    }

    func restore(_ id: UUID) {
        guard let index = deleted.firstIndex(where: { $0.id == id }) else { return }
        var task = deleted.remove(at: index)
        task.isCompleted = false
        task.completedAt = nil
        tasks.insert(task, at: 0)
        scheduleReminders(task)
        reorder()
        saveTasks()
        saveHistory()
    }

    func purge(_ id: UUID) {
        deleted.removeAll { $0.id == id }
        saveHistory()
    }

    func clearHistory() {
        deleted.removeAll()
        saveHistory()
    }

    func clearCompleted() {
        tasks.removeAll(where: \.isCompleted)
        reorder()
        saveTasks()
    }

    func resetRepeating() {
        if DotoLogic.resetRepeating(&tasks) {
            for task in tasks where !task.isCompleted { scheduleReminders(task) }
            reorder()
            saveTasks()
        }
    }

    private func reorder() {
        ordered = DotoLogic.ordered(tasks)
    }

    // MARK: Dışa aktarma

    func copyMarkdown() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(DotoLogic.markdown(tasks), forType: .string)
        copiedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { DotoStore.shared.copiedFeedback = false }
    }

    func exportMarkdown() {
        let markdown = DotoLogic.markdown(tasks)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "doto-\(PomoLedger.dayKey(Date())).md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.canCreateDirectories = true
        Hub.shared.close()
        NSApp.activate()
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            try? markdown.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    // MARK: Hatırlatmalar

    private func scheduleReminders(_ task: TaskItem) {
        cancelReminders(task.id)
        guard !task.isCompleted, let deadline = task.deadline else { return }
        let milestones: [(String, Double, String)] = [("24h", 24, "is due in 1 day."), ("12h", 12, "is due in 12 hours."), ("6h", 6, "is due in 6 hours.")]
        for (suffix, hours, message) in milestones {
            let seconds = deadline.addingTimeInterval(-hours * 3600).timeIntervalSinceNow
            if seconds > 5 {
                Notifier.shared.post(title: "doto", body: "\"\(task.title)\" \(message)", id: "\(task.id.uuidString)_\(suffix)", after: seconds, sound: true)
            }
        }
    }

    private func cancelReminders(_ id: UUID) {
        Notifier.shared.cancel(ids: ["24h", "12h", "6h"].map { "\(id.uuidString)_\($0)" })
    }

    // MARK: Kalıcılık

    private func saveTasks() {
        edits += 1
        tasksSaver.schedule { DotoStore.shared.tasksFile.save(DotoStore.shared.tasks) }
    }

    private func saveHistory() {
        edits += 1
        historySaver.schedule { DotoStore.shared.historyFile.save(DotoStore.shared.deleted) }
    }

    func flush(force: Bool = false) {
        if force {
            tasksSaver.cancel(); historySaver.cancel()
            tasksFile.save(tasks)
            historyFile.save(deleted)
        } else {
            tasksSaver.flush(); historySaver.flush()
        }
    }
}
