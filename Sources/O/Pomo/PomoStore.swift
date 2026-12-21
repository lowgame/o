import AppKit
import Observation
import OKit

/// Saniyeye hizalı tek-atımlık zamanlayıcı: saniyede en fazla bir güncelleme, uyku sonrası bitiş tarihinden doğru hesap.
@MainActor
@Observable
final class PomoStore {
    static let shared = PomoStore()

    private(set) var mode: TimerMode = .focus
    private(set) var remaining: Int = Int(TimerMode.focus.duration)
    private(set) var isRunning = false
    var showHistory = false
    private(set) var today: [SessionItem] = []
    /// Odak oturumunun bağlı olduğu doto görevi (bitince süresi göreve eklenir).
    private(set) var focusTask: FocusTask? = FocusTask.load() {
        didSet { FocusTask.save(focusTask) }
    }
    private(set) var history: [DayRecord] = []

    /// Menü çubuğu gibi SwiftUI dışı gözlemciler için (her saniye ve durum değişiminde).
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private var endDate: Date?
    private var pausedLeft: TimeInterval?
    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let sessionsFile = JSONFile<[SessionItem]>(folder: "pomo", file: "sessions.json")
    @ObservationIgnored private let historyFile = JSONFile<[DayRecord]>(folder: "pomo", file: "history.json")
    @ObservationIgnored private let saver = Debouncer(delay: 0.3)
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var edits = 0

    private init() {}

    var isIdle: Bool { !isRunning && pausedLeft == nil }

    var displayTime: String {
        String(format: "%02d:%02d", remaining / 60, remaining % 60)
    }

    var todayFocusCount: Int { today.filter { $0.mode == .focus && $0.isCompleted }.count }

    var todayFocusSeconds: TimeInterval {
        today.filter { $0.mode == .focus && $0.isCompleted }.reduce(0) { $0 + $1.duration }
    }

    var days: [PomoDay] { PomoLedger.days(today: today, history: history) }

    func start() {
        today = sessionsFile.load() ?? []
        history = historyFile.load() ?? []
        rollOver()
        syncFromCloud()
        let roll: @Sendable (Notification) -> Void = { _ in
            MainActor.assumeIsolated {
                PomoStore.shared.rollOver()
                PomoStore.shared.tick()
            }
        }
        observers.append(NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main, using: roll))
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: roll))
    }

    // MARK: Kontroller

    func toggle() {
        isRunning ? pause() : resume()
    }

    func resume() {
        guard !isRunning else { return }
        let left = pausedLeft ?? mode.duration
        if pausedLeft == nil { startedAt = Date() }
        pausedLeft = nil
        endDate = Date().addingTimeInterval(left)
        isRunning = true
        tick()
    }

    func pause() {
        guard isRunning, let endDate else { return }
        pausedLeft = max(1, endDate.timeIntervalSinceNow)
        self.endDate = nil
        isRunning = false
        timer?.invalidate()
        timer = nil
        notify()
    }

    func reset() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        pausedLeft = nil
        startedAt = nil
        isRunning = false
        remaining = Int(mode.duration)
        notify()
    }

    func switchMode(_ next: TimerMode) {
        guard next != mode || !isIdle else { return }
        mode = next
        reset()
    }

    func resetToday() {
        today.removeAll()
        save()
    }

    // MARK: Zamanlama

    private func tick() {
        timer?.invalidate()
        timer = nil
        guard isRunning, let endDate else { return }
        let left = endDate.timeIntervalSinceNow
        let shown = Int(ceil(left))
        if shown <= 0 {
            complete()
            return
        }
        if shown != remaining { remaining = shown }
        notify()
        // Gösterilen değerin değişeceği ana kadar uyu.
        let next = endDate.addingTimeInterval(-Double(shown - 1) + 0.005)
        let timer = Timer(fire: next, interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { PomoStore.shared.tick() }
        }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// doto'dan: bu görev için odaklan. Duraklatılmış odak varsa sürer, yoksa yeni odak başlar.
    func focus(on task: TaskItem) {
        focusTask = FocusTask(id: task.id, title: task.title)
        if mode != .focus { switchMode(.focus) }
        if !isRunning { resume() }
        notify()
    }

    func unlinkTask() {
        focusTask = nil
    }

    /// Görev tamamlandı ya da silindi: bağ kopar.
    func taskFinished(_ id: UUID) {
        if focusTask?.id == id { focusTask = nil }
    }

    private func complete() {
        let finished = mode
        let now = Date()
        if finished == .focus, let task = focusTask {
            DotoStore.shared.addFocus(task.id, seconds: finished.duration)
        }
        today.append(SessionItem(mode: finished, startedAt: startedAt ?? now.addingTimeInterval(-finished.duration), completedAt: now, duration: finished.duration, isCompleted: true))
        rollOver()
        save()
        Notifier.shared.post(title: "pomo", body: finished == .focus ? "focus session complete. ●" : "rest period complete. ○", sound: true)
        ScreenFlash.shared.flash()
        // Sonraki modu kur, başlatma kullanıcıda.
        mode = finished == .focus ? .rest : .focus
        reset()
    }

    private func rollOver() {
        if PomoLedger.rollOver(today: &today, history: &history) { save() }
    }

    /// Açılışta ve iCloud'da pomo değiştiğinde.
    func syncFromCloud() {
        let snapshot = edits
        sessionsFile.pullFromCloud { value in
            MainActor.assumeIsolated {
                let store = PomoStore.shared
                guard store.edits == snapshot, !store.saver.isPending else { return false }
                if value != store.today {
                    store.today = value
                    store.rollOver()
                }
                return true
            }
        }
        historyFile.pullFromCloud { value in
            MainActor.assumeIsolated {
                let store = PomoStore.shared
                guard store.edits == snapshot, !store.saver.isPending else { return false }
                if value != store.history {
                    store.history = value
                    store.rollOver()
                }
                return true
            }
        }
    }

    private func notify() {
        onChange?()
    }

    // MARK: Kalıcılık

    private func save() {
        edits += 1
        saver.schedule {
            let store = PomoStore.shared
            store.sessionsFile.save(store.today)
            store.historyFile.save(store.history)
        }
    }

    func flush(force: Bool = false) {
        if force {
            saver.cancel()
            sessionsFile.save(today)
            historyFile.save(history)
        } else {
            saver.flush()
        }
    }
}

/// Seans bitişinde ekranın üst kenarında 2 px'lik beyaz çizgi.
@MainActor
final class ScreenFlash {
    static let shared = ScreenFlash()
    private var window: NSWindow?

    func flash() {
        guard let screen = NSScreen.main else { return }
        let window = self.window ?? makeWindow()
        self.window = window
        let frame = screen.frame
        window.setFrame(NSRect(x: frame.minX, y: frame.maxY - 2, width: frame.width, height: 2), display: false)
        window.alphaValue = 0
        window.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.06
            window.animator().alphaValue = 1
        }, completionHandler: {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.24
                window.animator().alphaValue = 0
            }, completionHandler: {
                window.orderOut(nil)
            })
        })
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isOpaque = true
        window.backgroundColor = .white
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        return window
    }
}

/// pomo'nun odaklandığı görev. Uygulama yeniden açılınca da hatırlanır.
struct FocusTask: Codable, Equatable {
    let id: UUID
    let title: String

    private static let key = "pomo.focusTask"

    static func load() -> FocusTask? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(FocusTask.self, from: $0) }
    }

    static func save(_ task: FocusTask?) {
        if let task, let data = try? JSONEncoder().encode(task) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}
