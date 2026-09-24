import Foundation
import SwiftUI

@MainActor
public final class CloudSyncManager: ObservableObject {
    public static let shared = CloudSyncManager()

    @Published public var isSavedToCloudOverlayVisible: Bool = false
    private var dismissTask: Task<Void, Never>?

    private let fileManager = FileManager.default

    public init() {}

    public func saveAllToiCloud() {
        // 1. Broadcast to running apps to flush and sync their state
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("family.o.saveAll"),
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )

        // 2. Also ensure file sync at disk level for offline apps
        syncOfflineAppsToiCloud()

        // 3. Trigger HUD feedback
        triggerHUD()
    }

    public func triggerHUD() {
        dismissTask?.cancel()
        isSavedToCloudOverlayVisible = true

        dismissTask = Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    self.isSavedToCloudOverlayVisible = false
                }
            }
        }
    }

    private func syncOfflineAppsToiCloud() {
        let home = fileManager.homeDirectoryForCurrentUser
        let cloudDocs = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        guard fileManager.fileExists(atPath: cloudDocs.path) else { return }

        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!

        // Clippo
        syncFolder(
            from: appSupport.appendingPathComponent("Clippo", isDirectory: true),
            to: cloudDocs.appendingPathComponent("clippo", isDirectory: true)
        )

        // Doto
        syncFolder(
            from: appSupport.appendingPathComponent("Doto", isDirectory: true),
            to: cloudDocs.appendingPathComponent("doto", isDirectory: true)
        )

        // Pomo
        syncFolder(
            from: appSupport.appendingPathComponent("Pomo", isDirectory: true),
            to: cloudDocs.appendingPathComponent("pomo", isDirectory: true)
        )

        // Writo
        syncFolder(
            from: appSupport.appendingPathComponent("Writo", isDirectory: true),
            to: cloudDocs.appendingPathComponent("writo", isDirectory: true)
        )
    }

    private func syncFolder(from localDir: URL, to cloudDir: URL) {
        guard fileManager.fileExists(atPath: localDir.path) else { return }
        if !fileManager.fileExists(atPath: cloudDir.path) {
            try? fileManager.createDirectory(at: cloudDir, withIntermediateDirectories: true)
        }

        if let items = try? fileManager.contentsOfDirectory(at: localDir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
            for item in items {
                let cloudItem = cloudDir.appendingPathComponent(item.lastPathComponent)
                if !fileManager.fileExists(atPath: cloudItem.path) {
                    try? fileManager.copyItem(at: item, to: cloudItem)
                } else {
                    let localDate = (try? item.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    let cloudDate = (try? cloudItem.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    if localDate > cloudDate {
                        try? fileManager.removeItem(at: cloudItem)
                        try? fileManager.copyItem(at: item, to: cloudItem)
                    }
                }
            }
        }
    }
}
