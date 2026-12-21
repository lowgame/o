import AppKit

/// Yerel ana menü. writo komutları yalnızca writo penceresi öndeyken etkindir.
@MainActor
final class MainMenu: NSObject, NSMenuItemValidation {
    static let shared = MainMenu()

    func install() {
        let main = NSMenu()

        let app = submenu(in: main, "o")
        app.addItem(item("o Hakkında", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), target: NSApp))
        app.addItem(.separator())
        app.addItem(item("Paneli Aç", #selector(openHub), key: "o", mods: [.command, .shift]))
        app.addItem(.separator())
        app.addItem(item("o'yu Gizle", #selector(NSApplication.hide(_:)), key: "h", target: NSApp))
        app.addItem(item("Diğerlerini Gizle", #selector(NSApplication.hideOtherApplications(_:)), key: "h", mods: [.command, .option], target: NSApp))
        app.addItem(.separator())
        app.addItem(item("o'dan Çık", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))

        let file = submenu(in: main, "Dosya")
        file.addItem(item("Yeni Not", #selector(newNote), key: "n"))
        file.addItem(item("iCloud'a Kaydet", #selector(saveCloud), key: "s"))
        file.addItem(.separator())
        file.addItem(item("Pencereyi Kapat", #selector(NSWindow.performClose(_:)), key: "w", target: nil))

        let edit = submenu(in: main, "Düzen")
        edit.addItem(item("Geri Al", Selector(("undo:")), key: "z", target: nil))
        edit.addItem(item("Yinele", Selector(("redo:")), key: "z", mods: [.command, .shift], target: nil))
        edit.addItem(.separator())
        edit.addItem(item("Kes", #selector(NSText.cut(_:)), key: "x", target: nil))
        edit.addItem(item("Kopyala", #selector(NSText.copy(_:)), key: "c", target: nil))
        edit.addItem(item("Yapıştır", #selector(NSText.paste(_:)), key: "v", target: nil))
        edit.addItem(item("Tümünü Seç", #selector(NSText.selectAll(_:)), key: "a", target: nil))
        edit.addItem(.separator())
        edit.addItem(item("Ara", #selector(find), key: "f"))

        let note = submenu(in: main, "Not")
        note.addItem(item("Arşivle", #selector(archive), key: "\u{8}"))
        note.addItem(item("Arşivden Geri Al", #selector(undoArchive), key: "z", mods: [.command, .option]))
        note.addItem(item("Kalıcı Olarak Sil", #selector(deleteForever), key: "\u{8}", mods: [.command, .shift]))

        let view = submenu(in: main, "Görünüm")
        view.addItem(item("Kenar Çubuğu", #selector(toggleSidebar), key: "b"))
        view.addItem(item("Daktilo Modu", #selector(toggleTypewriter), key: "t"))
        view.addItem(item("Önizleme", #selector(togglePreview), key: "r"))
        view.addItem(item("Arşiv", #selector(toggleArchive), key: "l", mods: [.command, .shift]))
        view.addItem(.separator())
        view.addItem(item("Temayı Değiştir", #selector(cycleTheme), key: "d"))
        view.addItem(item("Tam Ekran", #selector(NSWindow.toggleFullScreen(_:)), key: "f", mods: [.command, .control], target: nil))

        let window = submenu(in: main, "Pencere")
        window.addItem(item("Küçült", #selector(NSWindow.performMiniaturize(_:)), key: "m", target: nil))
        window.addItem(item("Büyüt", #selector(NSWindow.performZoom(_:)), target: nil))
        NSApp.windowsMenu = window

        NSApp.mainMenu = main
    }

    private func submenu(in main: NSMenu, _ title: String) -> NSMenu {
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        holder.submenu = menu
        main.addItem(holder)
        return menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "", mods: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
        item(title, action, key: key, mods: mods, target: self)
    }

    private func item(_ title: String, _ action: Selector, key: String = "", mods: NSEvent.ModifierFlags = [.command], target: AnyObject?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = key.isEmpty ? [] : mods
        item.target = target
        return item
    }

    // MARK: Doğrulama

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let writo = WritoWindow.shared.isKey
        let store = WritoStore.shared
        switch item.action {
        case #selector(openHub), #selector(cycleTheme), #selector(saveCloud):
            return true
        case #selector(archive):
            return writo && store.selected.map { !$0.isArchived } == true
        case #selector(deleteForever):
            return writo && store.selected?.isArchived == true
        case #selector(toggleTypewriter):
            item.state = Settings.shared.typewriter ? .on : .off
            return writo
        case #selector(toggleSidebar):
            item.state = store.sidebarVisible ? .on : .off
            return writo
        case #selector(togglePreview):
            item.state = store.previewing ? .on : .off
            return writo && (store.selected != nil || store.previewing)
        case #selector(toggleArchive):
            item.state = store.isViewingArchive ? .on : .off
            return writo
        default:
            return writo
        }
    }

    // MARK: Eylemler

    @objc func openHub() { Hub.shared.show() }
    @objc func newNote() { WritoStore.shared.createNote() }
    @objc func find() { WritoStore.shared.focusSearch() }
    @objc func archive() { WritoStore.shared.archiveSelected() }
    @objc func undoArchive() { WritoStore.shared.undoArchive() }
    @objc func deleteForever() { WritoStore.shared.deleteSelectedForever() }
    @objc func toggleSidebar() { WritoStore.shared.toggleSidebar() }
    @objc func toggleTypewriter() { WritoStore.shared.toggleTypewriter() }
    @objc func togglePreview() { WritoStore.shared.togglePreview() }
    @objc func toggleArchive() { WritoStore.shared.toggleArchiveView() }
    @objc func cycleTheme() { Settings.shared.cycleTheme() }

    @objc func saveCloud() {
        if WritoWindow.shared.isKey {
            WritoStore.shared.saveToCloud()
        } else {
            Hub.shared.saveAll()
        }
    }
}
