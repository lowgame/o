import AppKit
import Observation
import OKit
import UniformTypeIdentifiers

@MainActor
@Observable
final class DotoStore {
    static let shared = DotoStore()

    enum Section { case tasks, notes, history }

    var section: Section = .tasks
    private(set) var tasks: [TaskItem] = []
    private(set) var ordered: [TaskItem] = []
    private(set) var deleted: [TaskItem] = []
    private(set) var notes: [NoteItem] = []
    var activeNoteID: UUID?
    var copiedFeedback = false
    /// iCloud'dan not içeriği gelince editörün yeniden yüklenmesi için.
    private(set) var cloudRevision = 0

    /// Not içerikleri gözlem dışında tutulur: yazarken sekme çubuğu yeniden çizilmez.
    @ObservationIgnored private var contents: [UUID: String] = [:]
    @ObservationIgnored private var edited: [UUID: Date] = [:]
    @ObservationIgnored private let tasksFile = JSONFile<[TaskItem]>(folder: "doto", file: "tasks.json")
    @ObservationIgnored private let historyFile = JSONFile<[TaskItem]>(folder: "doto", file: "history.json")
    @ObservationIgnored private let notesFile = JSONFile<[NoteItem]>(folder: "doto", file: "notes.json")
    @ObservationIgnored private let tasksSaver = Debouncer(delay: 0.3)
    @ObservationIgnored private let historySaver = Debouncer(delay: 0.3)
    @ObservationIgnored private let notesSaver = Debouncer(delay: 0.6)
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// Açılıştan beri yerel değişiklik sayısı: iCloud'dan gelen veri yalnızca dokunulmamışsa uygulanır.
    @ObservationIgnored private var edits = 0

    private init() {}

    func start() {
        tasks = tasksFile.load() ?? []
        deleted = historyFile.load() ?? []
        let loadedNotes = notesFile.load() ?? []
        if loadedNotes.isEmpty {
            notes = [NoteItem(title: "scratch")]
            contents[notes[0].id] = ""
        } else {
            notes = loadedNotes.map { var note = $0; note.content = ""; return note }
            for note in loadedNotes { contents[note.id] = note.content }
        }
        activeNoteID = notes.first?.id
        resetRepeating()
        reorder()
        pullFromCloud()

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

    private func pullFromCloud() {
        tasksFile.pullFromCloud { value in
            MainActor.assumeIsolated {
                let store = DotoStore.shared
                guard store.edits == 0 else { return }
                store.tasks = value
                store.resetRepeating()
                store.reorder()
            }
        }
        historyFile.pullFromCloud { value in
            MainActor.assumeIsolated {
                let store = DotoStore.shared
                guard store.edits == 0 else { return }
                store.deleted = value
            }
        }
        notesFile.pullFromCloud { value in
            MainActor.assumeIsolated {
                let store = DotoStore.shared
                guard store.edits == 0, !value.isEmpty else { return }
                store.notes = value.map { var note = $0; note.content = ""; return note }
                store.contents = Dictionary(value.map { ($0.id, $0.content) }, uniquingKeysWith: { first, _ in first })
                if !store.notes.contains(where: { $0.id == store.activeNoteID }) { store.activeNoteID = store.notes.first?.id }
                store.cloudRevision += 1
            }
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
        if tasks[index].isCompleted { cancelReminders(id) } else { scheduleReminders(tasks[index]) }
        reorder()
        saveTasks()
    }

    /// Silme geri alınabilir: görev geçmişe taşınır.
    func delete(_ id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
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

    // MARK: Notlar

    func content(of id: UUID) -> String { contents[id] ?? "" }

    func updateContent(_ id: UUID, _ text: String) {
        contents[id] = text
        edited[id] = Date()
        saveNotes()
    }

    @discardableResult
    func addNote() -> UUID {
        let note = NoteItem(title: "note \(notes.count + 1)")
        notes.append(note)
        contents[note.id] = ""
        activeNoteID = note.id
        saveNotes()
        return note.id
    }

    func rename(_ id: UUID, to title: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        notes[index].title = trimmed.isEmpty ? "note" : trimmed
        notes[index].updatedAt = Date()
        saveNotes()
    }

    func deleteNote(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes.remove(at: index)
        contents[id] = nil
        if notes.isEmpty {
            let fresh = NoteItem(title: "scratch")
            notes = [fresh]
            contents[fresh.id] = ""
        }
        if activeNoteID == id { activeNoteID = notes[min(index, notes.count - 1)].id }
        saveNotes()
    }

    func searchNotes(_ query: String) -> [NoteItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return notes }
        return notes.filter { $0.title.localizedCaseInsensitiveContains(trimmed) || content(of: $0.id).localizedCaseInsensitiveContains(trimmed) }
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

    private func saveNotes() {
        edits += 1
        notesSaver.schedule { DotoStore.shared.writeNotes() }
    }

    private func writeNotes() {
        notesFile.save(notes.map { note in
            var note = note
            note.content = contents[note.id] ?? ""
            if let date = edited[note.id] { note.updatedAt = date }
            return note
        })
    }

    func flush(force: Bool = false) {
        if force {
            tasksSaver.cancel(); historySaver.cancel(); notesSaver.cancel()
            tasksFile.save(tasks)
            historyFile.save(deleted)
            writeNotes()
        } else {
            tasksSaver.flush(); historySaver.flush(); notesSaver.flush()
        }
    }
}
