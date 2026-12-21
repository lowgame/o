import Foundation

/// doto/tasks.json ve doto/history.json ile birebir aynı şema.
public struct TaskItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var isCompleted: Bool
    public var completedAt: Date?
    public var isRepeat: Bool
    public var dueDate: Date?
    public let createdAt: Date
    public var lastResetDate: Date?
    /// pomo'da bu göreve bağlı tamamlanan odak süresi (saniye). Eski dosyalarda yok: nil.
    public var focusSeconds: TimeInterval?

    public init(
        id: UUID = UUID(),
        title: String,
        isCompleted: Bool = false,
        completedAt: Date? = nil,
        isRepeat: Bool = false,
        dueDate: Date? = nil,
        createdAt: Date = Date(),
        lastResetDate: Date? = nil
    ) {
        self.id = id
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isCompleted = isCompleted
        self.completedAt = completedAt
        self.isRepeat = isRepeat
        self.dueDate = dueDate
        self.createdAt = createdAt
        self.lastResetDate = lastResetDate
    }

    /// Son tarih gününün 23:59:59'u.
    public var deadline: Date? {
        guard let dueDate else { return nil }
        let calendar = Calendar.current
        var parts = calendar.dateComponents([.year, .month, .day], from: dueDate)
        parts.hour = 23
        parts.minute = 59
        parts.second = 59
        return calendar.date(from: parts)
    }

    public func dueLabel(now: Date = Date()) -> String? {
        guard let dueDate else { return nil }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: dueDate)).day ?? 0
        if days < 0 { return "overdue" }
        if days == 0 { return "today" }
        if days <= 5 { return "due in \(days)" }
        return Self.shortDate.string(from: dueDate)
    }

    private static let shortDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "d MMM"
        return formatter
    }()
}

/// doto/notes.json ile aynı şema.
public struct NoteItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var content: String
    public let createdAt: Date
    public var updatedAt: Date

    public init(id: UUID = UUID(), title: String = "note", content: String = "", createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = trimmed.isEmpty ? "note" : trimmed
        self.content = content
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public enum DotoLogic {
    /// Not satırından görev başlığı: liste ve onay kutusu işaretleri ile başlık #'leri atılır.
    public static func taskTitle(fromLine line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [#"^[-*+•]\s*\[[ xX]?\]\s*"#, #"^[-*+•]\s+"#, #"^\d+[.)]\s+"#, #"^#+\s*"#, #"^\[[ xX]?\]\s*"#]
        for pattern in patterns {
            if let range = text.range(of: pattern, options: .regularExpression) {
                text.removeSubrange(range)
                break
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Eski doto notunun writo'daki metni: boşsa nil; özel başlık ilk satırda yoksa başa eklenir.
    public static func writoText(for note: NoteItem) -> String? {
        let body = note.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        let title = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let isGeneric = title.isEmpty || title == "scratch" || title == "note" || title.range(of: #"^note \d+$"#, options: .regularExpression) != nil
        if isGeneric || WritoText.title(of: body).caseInsensitiveCompare(title) == .orderedSame {
            return body + "\n"
        }
        return "\(title)\n\n\(body)\n"
    }

    /// Aktifler önce (son tarihi olanlar tarihe göre, sonra oluşturulma), ardından tamamlananlar (en yeni üstte).
    public static func ordered(_ tasks: [TaskItem]) -> [TaskItem] {
        let active = tasks.filter { !$0.isCompleted }.sorted { a, b in
            switch (a.deadline, b.deadline) {
            case let (x?, y?): return x < y
            case (.some, .none): return true
            case (.none, .some): return false
            case (.none, .none): return a.createdAt < b.createdAt
            }
        }
        let done = tasks.filter(\.isCompleted).sorted {
            ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt)
        }
        return active + done
    }

    /// Önceki günlerde tamamlanmış tekrar eden görevleri yeniden açar. Değişiklik olduysa true.
    @discardableResult
    public static func resetRepeating(_ tasks: inout [TaskItem], now: Date = Date()) -> Bool {
        let todayStart = Calendar.current.startOfDay(for: now)
        var changed = false
        for index in tasks.indices where tasks[index].isRepeat && tasks[index].isCompleted {
            if let completedAt = tasks[index].completedAt, completedAt < todayStart {
                tasks[index].isCompleted = false
                tasks[index].completedAt = nil
                tasks[index].lastResetDate = now
                changed = true
            }
        }
        return changed
    }

    public static func markdown(_ tasks: [TaskItem], now: Date = Date()) -> String {
        let ordered = ordered(tasks)
        let active = ordered.filter { !$0.isCompleted }
        let done = ordered.filter(\.isCompleted)
        var lines = ["# todo", "", "## Active"]
        if active.isEmpty {
            lines.append("*(no active tasks)*")
        } else {
            for task in active {
                var extra = task.isRepeat ? " ·· repeat" : ""
                if let due = task.dueLabel(now: now) { extra += " [due: \(due)]" }
                lines.append("- [ ] \(task.title)\(extra)")
            }
        }
        lines += ["", "## Completed"]
        if done.isEmpty {
            lines.append("*(no completed tasks)*")
        } else {
            for task in done {
                lines.append("- [x] \(task.title)\(task.isRepeat ? " ·· repeat" : "")")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
