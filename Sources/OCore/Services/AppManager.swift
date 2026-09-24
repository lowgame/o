import Foundation
import AppKit

@MainActor
public final class AppManager: ObservableObject {
    public static let shared = AppManager()

    @Published public private(set) var statuses: [FamilyAppId: FamilyAppStatus] = [:]

    private var fileManager = FileManager.default
    private var refreshTimer: Timer?

    public init() {
        for app in FamilyAppId.allCases {
            statuses[app] = FamilyAppStatus(app: app)
        }
        setupWorkspaceObservers()
        refreshAll()

        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshAll()
            }
        }
    }

    deinit {
        refreshTimer?.invalidate()
    }

    private func setupWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(
            self,
            selector: #selector(handleWorkspaceChange),
            name: NSWorkspace.didLaunchApplicationNotification,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(handleWorkspaceChange),
            name: NSWorkspace.didTerminateApplicationNotification,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(handleWorkspaceChange),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
    }

    @objc private func handleWorkspaceChange(_ notification: Notification) {
        refreshAll()
    }

    public func refreshAll() {
        for app in FamilyAppId.allCases {
            let isInstalled = fileManager.fileExists(atPath: app.applicationURL.path)
            let isRunning = checkIsRunning(app)
            let stat = readLiveStat(for: app)

            statuses[app] = FamilyAppStatus(
                app: app,
                isInstalled: isInstalled,
                isRunning: isRunning,
                liveStat: stat
            )
        }
    }

    public func checkIsRunning(_ app: FamilyAppId) -> Bool {
        let runningApps = NSWorkspace.shared.runningApplications
        return runningApps.contains { running in
            if let bundleId = running.bundleIdentifier, bundleId.lowercased() == app.bundleIdentifier.lowercased() {
                return true
            }
            if let name = running.localizedName?.lowercased(), name == app.displayName.lowercased() || name == app.title.lowercased() {
                return true
            }
            return false
        }
    }

    public func runningAppInstance(for app: FamilyAppId) -> NSRunningApplication? {
        let runningApps = NSWorkspace.shared.runningApplications
        return runningApps.first { running in
            if let bundleId = running.bundleIdentifier, bundleId.lowercased() == app.bundleIdentifier.lowercased() {
                return true
            }
            if let name = running.localizedName?.lowercased(), name == app.displayName.lowercased() || name == app.title.lowercased() {
                return true
            }
            return false
        }
    }

    public func toggleApp(_ app: FamilyAppId) {
        if checkIsRunning(app) {
            if app == .writo {
                if let instance = runningAppInstance(for: app) {
                    instance.activate()
                }
            } else {
                DistributedNotificationCenter.default().postNotificationName(
                    Notification.Name(app.toggleNotificationName),
                    object: nil,
                    userInfo: nil,
                    deliverImmediately: true
                )
            }
        } else {
            launchApp(app)
        }
    }

    public func launchApp(_ app: FamilyAppId) {
        let url = app.applicationURL
        guard fileManager.fileExists(atPath: url.path) else { return }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = (app == .writo)
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.refreshAll()
                if app != .writo {
                    DistributedNotificationCenter.default().postNotificationName(
                        Notification.Name(app.toggleNotificationName),
                        object: nil,
                        userInfo: nil,
                        deliverImmediately: true
                    )
                }
            }
        }
    }

    public func terminateApp(_ app: FamilyAppId) {
        guard let running = runningAppInstance(for: app) else { return }
        running.terminate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.refreshAll()
        }
    }

    public func launchAll() {
        for app in FamilyAppId.allCases {
            if !checkIsRunning(app) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = false
                NSWorkspace.shared.openApplication(at: app.applicationURL, configuration: config, completionHandler: nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.refreshAll()
        }
    }

    public func terminateAll() {
        for app in FamilyAppId.allCases {
            terminateApp(app)
        }
    }

    public func broadcastHubState(isRunning: Bool) {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("family.o.hubState"),
            object: nil,
            userInfo: ["isRunning": isRunning],
            deliverImmediately: true
        )
    }

    // MARK: - Live Stats Reader (Safe & Local-First)

    private func readLiveStat(for app: FamilyAppId) -> String {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!

        switch app {
        case .clippo:
            let fileURL = appSupport.appendingPathComponent("Clippo/history.json")
            if let data = try? Data(contentsOf: fileURL),
               let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                return "\(items.count) öge"
            }
            return "hazır"

        case .doto:
            let tasksURL = appSupport.appendingPathComponent("Doto/tasks.json")
            if let data = try? Data(contentsOf: tasksURL),
               let tasks = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                let activeCount = tasks.filter { !($0["isCompleted"] as? Bool ?? false) }.count
                return "\(activeCount) görev"
            }
            return "hazır"

        case .pomo:
            let sessionsURL = appSupport.appendingPathComponent("Pomo/history.json")
            if let data = try? Data(contentsOf: sessionsURL),
               let history = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                return "\(history.count) seans"
            }
            return "odak"

        case .writo:
            let writoDir = appSupport.appendingPathComponent("Writo")
            if let files = try? fileManager.contentsOfDirectory(atPath: writoDir.path) {
                let noteFiles = files.filter { $0.hasSuffix(".md") }
                return "\(noteFiles.count) not"
            }
            return "yazı"
        }
    }
}
