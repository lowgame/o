import AppKit
import OKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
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
        HotKey.shared.register()
        DebugHooks.install()

        // writo notları arka planda önceden okunur: pencere ilk açılışta anında dolu gelir.
        WritoStore.shared.load()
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
