import Foundation

public enum TimerMode: String, Codable, CaseIterable, Sendable {
    case focus
    case rest

    public var duration: TimeInterval {
        switch self {
        case .focus: return 25 * 60
        case .rest: return 5 * 60
        }
    }

    public var shortLabel: String {
        switch self {
        case .focus: return "25m"
        case .rest: return "5m"
        }
    }
}

/// pomo/sessions.json ile aynı şema.
public struct SessionItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let mode: TimerMode
    public let startedAt: Date
    public var completedAt: Date?
    public let duration: TimeInterval
    public var isCompleted: Bool

    public init(id: UUID = UUID(), mode: TimerMode, startedAt: Date, completedAt: Date?, duration: TimeInterval, isCompleted: Bool) {
        self.id = id
        self.mode = mode
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.duration = duration
        self.isCompleted = isCompleted
    }
}

/// pomo/history.json ile aynı şema.
public struct DayRecord: Codable, Equatable, Sendable {
    public let dateString: String
    public var completedFocusCount: Int
    public var totalFocusSeconds: TimeInterval

    public init(dateString: String, completedFocusCount: Int, totalFocusSeconds: TimeInterval) {
        self.dateString = dateString
        self.completedFocusCount = completedFocusCount
        self.totalFocusSeconds = totalFocusSeconds
    }
}

public struct PomoDay: Identifiable, Equatable, Sendable {
    public var id: String { dateString }
    public let dateString: String
    public let label: String
    public let count: Int
    public let seconds: TimeInterval
}

public enum PomoLedger {
    public static func dayKey(_ date: Date) -> String {
        keyFormatter.string(from: date)
    }

    /// Bugüne ait olmayan oturumları geçmiş kayıtlarına taşır (eski sürüm uygulama kapalıyken gün değişirse bunu kaçırıyordu).
    @discardableResult
    public static func rollOver(today: inout [SessionItem], history: inout [DayRecord], now: Date = Date()) -> Bool {
        let todayKey = dayKey(now)
        var moved: [String: (count: Int, seconds: TimeInterval)] = [:]
        var kept: [SessionItem] = []
        for session in today {
            let key = dayKey(session.completedAt ?? session.startedAt)
            if key == todayKey {
                kept.append(session)
            } else if session.mode == .focus && session.isCompleted {
                var entry = moved[key] ?? (0, 0)
                entry.count += 1
                entry.seconds += session.duration
                moved[key] = entry
            } else {
                moved[key] = moved[key] ?? (0, 0)
            }
        }
        guard kept.count != today.count else { return false }
        for (key, entry) in moved where entry.count > 0 {
            if let index = history.firstIndex(where: { $0.dateString == key }) {
                history[index].completedFocusCount += entry.count
                history[index].totalFocusSeconds += entry.seconds
            } else {
                history.append(DayRecord(dateString: key, completedFocusCount: entry.count, totalFocusSeconds: entry.seconds))
            }
        }
        history.sort { $0.dateString > $1.dateString }
        today = kept
        return true
    }

    public static func days(today: [SessionItem], history: [DayRecord], now: Date = Date()) -> [PomoDay] {
        let todayKey = dayKey(now)
        let focus = today.filter { $0.mode == .focus && $0.isCompleted }
        var days = [PomoDay(dateString: todayKey, label: "today", count: focus.count, seconds: focus.reduce(0) { $0 + $1.duration })]
        for record in history.sorted(by: { $0.dateString > $1.dateString }) where record.dateString != todayKey {
            days.append(PomoDay(dateString: record.dateString, label: label(for: record.dateString, now: now), count: record.completedFocusCount, seconds: record.totalFocusSeconds))
        }
        return days
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }

    static func label(for key: String, now: Date) -> String {
        guard let date = keyFormatter.date(from: key) else { return key }
        let calendar = Calendar.current
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "yesterday"
        }
        return displayFormatter.string(from: date).lowercased()
    }

    private static let keyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    private static let displayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM"
        formatter.locale = Locale(identifier: "en_US")
        return formatter
    }()
}
