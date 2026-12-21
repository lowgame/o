import AppKit
import OKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var cloudWatcher: CloudWatcher?
    private var wakeObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.shared.applyTheme()
        MainMenu.shared.install()
        Notifier.shared.prepare()
        CloudMirror.shared.resumeJournal()

        // Önce menü çubuğu: kullanıcı simgeyi hemen görür; veri yüklemeleri küçük JSON'lar.
        Hub.shared.install()
        ClippoStore.shared.start()
        DotoStore.shared.start()
        PomoStore.shared.start()
        NotoStore.shared.start()
        HotKeyCenter.shared.install()
        DebugHooks.install()

        // writo notları arka planda önceden okunur: pencere ilk açılışta anında dolu gelir.
        WritoStore.shared.load()
        watchCloud()
    }

    /// Başka bir Mac'teki değişiklikler o açıkken de gelir: iCloud bir klasörü değiştirince o modül yeniden eşitlenir.
    private func watchCloud() {
        let watcher = CloudWatcher(folders: ["writo", "noto", "doto", "pomo", "clippo"]) { folders in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { AppDelegate.sync(folders) }
            }
        }
        watcher.start()
        cloudWatcher = watcher
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppDelegate.sync(["writo", "noto", "doto", "pomo", "clippo"]) }
        }
    }

    static func sync(_ folders: Set<String>) {
        if folders.contains("writo") { WritoStore.shared.reconcileCloud() }
        if folders.contains("noto") { NotoStore.shared.syncFromCloud() }
        if folders.contains("doto") { DotoStore.shared.syncFromCloud() }
        if folders.contains("pomo") { PomoStore.shared.syncFromCloud() }
        if folders.contains("clippo") { ClippoStore.shared.syncFromCloud() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { Hub.shared.show() }
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        ClippoStore.shared.flush(force: true)
        DotoStore.shared.flush(force: true)
        PomoStore.shared.flush(force: true)
        NotoStore.shared.flush(force: true)
        WritoStore.shared.flushForTermination()
        ioQueue.sync {}
        // iCloud yansıması en iyi çabayla: takılıysa çıkışı en fazla 1,5 sn bekletir.
        CloudMirror.shared.wait(timeout: 1.5)
    }
}
