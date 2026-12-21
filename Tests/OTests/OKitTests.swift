import XCTest
@testable import OKit

final class WritoTextTests: XCTestCase {
    func testTitleSkipsBlankLinesAndHashes() {
        XCTAssertEqual(WritoText.title(of: "\n\n## Başlık  \ngövde"), "Başlık")
        XCTAssertEqual(WritoText.title(of: ""), "")
        XCTAssertEqual(WritoText.title(of: "   \n\t\n"), "")
    }

    func testSlugMatchesOldWritoRules() {
        XCTAssertEqual(WritoText.slug("Merhaba Dünya"), "merhaba-dunya")
        XCTAssertEqual(WritoText.slug("İstanbul'da Işık Çağı"), "istanbulda-isik-cagi")
        XCTAssertEqual(WritoText.slug("çok uzun bir başlık burada duruyor"), "cok-uzun-bir-baslik")
        XCTAssertEqual(WritoText.slug("  --a  b--  "), "a-b")
        XCTAssertEqual(WritoText.slug("!!!", now: Date(timeIntervalSince1970: 42)), "not-42")
    }

    func testCounts() {
        XCTAssertEqual(WritoText.wordCount("bir iki\nüç\t dört  "), 4)
        XCTAssertEqual(WritoText.wordCount(""), 0)
        XCTAssertEqual(WritoText.charCount("çay"), 3)
    }

    func testSanitizedFilename() {
        XCTAssertEqual(WritoText.sanitizedFilename("../a/b.md"), "a-b.md")
        XCTAssertEqual(WritoText.sanitizedFilename("  notlar  "), "notlar.md")
        XCTAssertNil(WritoText.sanitizedFilename(" .. "))
    }
}

final class NoteVaultTests: XCTestCase {
    private var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("o-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func testCreateSaveRenameArchiveDelete() throws {
        let vault = NoteVault(dir: dir, useCloud: false)
        let id = UUID()
        XCTAssertEqual(vault.create(id: id, content: "İlk Not\n\nmetin"), "ilk-not.md")
        XCTAssertEqual(vault.save(id: id, content: "İkinci Başlık\n\nmetin"), "ikinci-baslik.md")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("ilk-not.md").path))

        // Aynı başlıkla ikinci not benzersiz ad alır.
        let other = UUID()
        XCTAssertEqual(vault.create(id: other, content: "İkinci Başlık"), "ikinci-baslik-2.md")

        // Özel ad, başlık değişse de korunur.
        XCTAssertEqual(vault.rename(id: id, to: "benim adım"), "benim adım.md")
        XCTAssertEqual(vault.save(id: id, content: "Bambaşka"), "benim adım.md")

        // Arşivle / geri getir tahribatsız.
        XCTAssertEqual(vault.setArchived(id: id, true), "benim adım.md")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent(".archive/benim adım.md").path))
        XCTAssertEqual(vault.setArchived(id: id, false), "benim adım.md")

        let reloaded = NoteVault(dir: dir, useCloud: false).loadAll()
        XCTAssertEqual(reloaded.count, 2)
        XCTAssertEqual(reloaded.first { $0.filename == "benim adım.md" }?.isCustom, true)
        XCTAssertEqual(reloaded.first { $0.filename == "benim adım.md" }?.content, "Bambaşka")

        vault.delete(id: other)
        XCTAssertEqual(NoteVault(dir: dir, useCloud: false).loadAll().count, 1)
    }

    func testUntitledNoteKeepsItsName() {
        let vault = NoteVault(dir: dir, useCloud: false)
        let id = UUID()
        let name = vault.create(id: id, content: "")
        XCTAssertTrue(name.hasPrefix("not-"))
        Thread.sleep(forTimeInterval: 1.1)
        XCTAssertEqual(vault.save(id: id, content: "   "), name)
    }
}

final class ClipSearchTests: XCTestCase {
    func testFilterAndMatches() {
        let a = ClipItem(content: "Merhaba dünya\nikinci satır dünya")
        let b = ClipItem(content: "başka bir şey")
        let words = ClipSearch.words(in: "  dünya  merhaba ")
        XCTAssertEqual(words, ["dünya", "merhaba"])
        XCTAssertEqual(ClipSearch.filter([a, b], words: words).map(\.id), [a.id])
        let matches = ClipSearch.matches(in: [a], words: ["dünya"])
        XCTAssertEqual(matches.map(\.line), [1, 2])
    }
}

final class DotoLogicTests: XCTestCase {
    func testOrderingAndReset() {
        let now = Date()
        let yesterday = now.addingTimeInterval(-86_400)
        var tasks = [
            TaskItem(title: "done", isCompleted: true, completedAt: now),
            TaskItem(title: "later", createdAt: now),
            TaskItem(title: "due", dueDate: now.addingTimeInterval(86_400)),
            TaskItem(title: "repeat", isCompleted: true, completedAt: yesterday, isRepeat: true)
        ]
        XCTAssertEqual(DotoLogic.ordered(tasks).map(\.title), ["due", "later", "done", "repeat"])
        XCTAssertTrue(DotoLogic.resetRepeating(&tasks, now: now))
        XCTAssertFalse(tasks[3].isCompleted)
        XCTAssertFalse(DotoLogic.resetRepeating(&tasks, now: now))
    }

    func testDecodesOldDotoJSON() throws {
        let json = #"[{"id":"6B1F6E3A-1F0C-4F7D-9C55-6C0E7B9F9A11","title":"süt al","isCompleted":false,"isRepeat":true,"createdAt":700000000}]"#
        let tasks = try JSONDecoder().decode([TaskItem].self, from: Data(json.utf8))
        XCTAssertEqual(tasks.first?.title, "süt al")
        XCTAssertEqual(tasks.first?.isRepeat, true)
    }
}

final class PomoLedgerTests: XCTestCase {
    func testRollOverMovesYesterdayIntoHistory() {
        let now = Date()
        let yesterday = now.addingTimeInterval(-86_400)
        var today = [
            SessionItem(mode: .focus, startedAt: yesterday, completedAt: yesterday, duration: 1500, isCompleted: true),
            SessionItem(mode: .focus, startedAt: now, completedAt: now, duration: 1500, isCompleted: true)
        ]
        var history: [DayRecord] = []
        XCTAssertTrue(PomoLedger.rollOver(today: &today, history: &history, now: now))
        XCTAssertEqual(today.count, 1)
        XCTAssertEqual(history.first?.dateString, PomoLedger.dayKey(yesterday))
        XCTAssertEqual(history.first?.completedFocusCount, 1)
        let days = PomoLedger.days(today: today, history: history, now: now)
        XCTAssertEqual(days.map(\.label), ["today", "yesterday"])
        XCTAssertEqual(PomoLedger.duration(3_900), "1h 5m")
    }
}

final class StorageTests: XCTestCase {
    func testJSONFileRoundTripAndDebouncerFlush() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("o-json-\(UUID().uuidString)")
        OPaths.rootOverride = root
        defer {
            OPaths.rootOverride = nil
            try? FileManager.default.removeItem(at: root)
        }
        let file = JSONFile<[String]>(folder: "x", file: "a.json")
        file.save(["bir", "iki"])
        ioQueue.sync {}
        XCTAssertEqual(file.load(), ["bir", "iki"])

        var ran = false
        let debouncer = Debouncer(delay: 10)
        debouncer.schedule { ran = true }
        XCTAssertTrue(debouncer.isPending)
        debouncer.flush()
        XCTAssertTrue(ran)
        XCTAssertFalse(debouncer.isPending)
    }
}

final class CloudMirrorTests: XCTestCase {
    private var root: URL!

    override func setUp() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("o-cloud-\(UUID().uuidString)")
        OPaths.rootOverride = root
        OPaths.cloudOverrideEnabled = true
    }

    override func tearDown() {
        OPaths.rootOverride = nil
        OPaths.cloudOverrideEnabled = false
        try? FileManager.default.removeItem(at: root)
    }

    private var cloud: URL { root.appendingPathComponent("cloud") }

    func testSaveMirrorsAndNewerCloudIsPulled() throws {
        let file = JSONFile<[String]>(folder: "x", file: "a.json")
        file.save(["yerel"])
        ioQueue.sync {}
        XCTAssertTrue(CloudMirror.shared.wait(timeout: 2))
        let cloudFile = cloud.appendingPathComponent("x/a.json")
        XCTAssertEqual(try JSONDecoder().decode([String].self, from: Data(contentsOf: cloudFile)), ["yerel"])

        // Başka bir Mac'ten daha yeni kopya geldi.
        try JSONEncoder().encode(["bulut"]).write(to: cloudFile)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: cloudFile.path)
        let pulled = expectation(description: "pull")
        file.pullFromCloud { value in
            XCTAssertEqual(value, ["bulut"])
            pulled.fulfill()
        }
        wait(for: [pulled], timeout: 3)
        XCTAssertEqual(file.load(), ["yerel"], "yerel dosya, store uygulayana kadar değişmez")
    }

    func testTextFileMirrorsAndPullsNewerCloudCopy() throws {
        let file = TextFile(folder: "noto", file: "noto.md")
        XCTAssertNil(file.load())
        file.save("tek sayfa")
        ioQueue.sync {}
        XCTAssertTrue(CloudMirror.shared.wait(timeout: 2))
        XCTAssertEqual(file.load(), "tek sayfa")
        let cloudFile = cloud.appendingPathComponent("noto/noto.md")
        XCTAssertEqual(try String(contentsOf: cloudFile, encoding: .utf8), "tek sayfa")

        try "diğer Mac".write(to: cloudFile, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: cloudFile.path)
        let pulled = expectation(description: "pull")
        file.pullFromCloud { text in
            XCTAssertEqual(text, "diğer Mac")
            pulled.fulfill()
        }
        wait(for: [pulled], timeout: 3)
    }

    func testNoteVaultScanPullsNewerCloudNotesAndPushesLocalOnes() throws {
        let local = root.appendingPathComponent("local/Writo")
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        let vault = NoteVault(dir: local, useCloud: true)
        let id = UUID()
        ioQueue.sync { _ = vault.create(id: id, content: "Yerel Not") }
        XCTAssertTrue(CloudMirror.shared.wait(timeout: 2))
        XCTAssertTrue(FileManager.default.fileExists(atPath: cloud.appendingPathComponent("writo/yerel-not.md").path))

        try "Uzak Not".write(to: cloud.appendingPathComponent("writo/uzak-not.md"), atomically: true, encoding: .utf8)
        let scanned = expectation(description: "scan")
        nonisolated(unsafe) var files: [NoteVault.CloudFile] = []
        vault.scanCloud { result in
            files = result
            scanned.fulfill()
        }
        wait(for: [scanned], timeout: 3)
        XCTAssertEqual(files.map(\.filename), ["uzak-not.md"])
        let changes = ioQueue.sync { vault.apply(files) }
        XCTAssertEqual(changes.count, 1)
        XCTAssertTrue(changes[0].isNew)
        XCTAssertEqual(changes[0].entry.content, "Uzak Not")

        // Arşivleme bulutta da taşınır.
        ioQueue.sync { _ = vault.setArchived(id: id, true) }
        XCTAssertTrue(CloudMirror.shared.wait(timeout: 2))
        XCTAssertTrue(FileManager.default.fileExists(atPath: cloud.appendingPathComponent("writo/.archive/yerel-not.md").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cloud.appendingPathComponent("writo/yerel-not.md").path))
        let journal = try Data(contentsOf: root.appendingPathComponent("local/o/cloud-journal.json"))
        XCTAssertEqual(try JSONDecoder().decode([[String]].self, from: journal), [], "tamamlanan işlemler günlükten silinir")
    }
}
