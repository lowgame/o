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
        let rejected = expectation(description: "reddedilen")
        file.pullFromCloud { value in
            XCTAssertEqual(value, ["bulut"])
            rejected.fulfill()
            return false
        }
        wait(for: [rejected], timeout: 3)
        ioQueue.sync {}
        XCTAssertEqual(file.load(), ["yerel"], "store kabul etmezse yerel dosya değişmez")

        let accepted = expectation(description: "kabul")
        file.pullFromCloud { _ in
            accepted.fulfill()
            return true
        }
        wait(for: [accepted], timeout: 3)
        ioQueue.sync {}
        XCTAssertEqual(file.load(), ["bulut"], "kabul edilince yerel kopya bulutunkine eşitlenir")
    }

    func testSyncResolution() {
        let early = Date(timeIntervalSince1970: 100), late = Date(timeIntervalSince1970: 200)
        XCTAssertEqual(NoteVault.resolve(base: nil, local: "a", cloud: "b", localDate: early, cloudDate: late), .pull)
        XCTAssertEqual(NoteVault.resolve(base: nil, local: "a", cloud: "b", localDate: late, cloudDate: early), .push)
        XCTAssertEqual(NoteVault.resolve(base: "a", local: "a", cloud: "b", localDate: late, cloudDate: early), .pull, "yalnız bulut değişti")
        XCTAssertEqual(NoteVault.resolve(base: "b", local: "a", cloud: "b", localDate: early, cloudDate: late), .push, "yalnız yerel değişti")
        XCTAssertEqual(NoteVault.resolve(base: "c", local: "a", cloud: "b", localDate: early, cloudDate: late), .conflict)
    }

    func testNoteVaultKeepsBothVersionsOnConflict() throws {
        let local = root.appendingPathComponent("local/Writo")
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        let vault = NoteVault(dir: local, useCloud: true)
        let id = UUID()
        let name = ioQueue.sync { vault.create(id: id, content: "Ortak\n\nilk") }
        XCTAssertTrue(CloudMirror.shared.wait(timeout: 2))
        XCTAssertTrue(CloudMirror.shared.wait(timeout: 2))

        // İki Mac de son eşitlemeden sonra aynı notu değiştirdi.
        let localFile = local.appendingPathComponent(name)
        let cloudFile = cloud.appendingPathComponent("writo/\(name)")
        try "Ortak\n\nyerel".write(to: localFile, atomically: true, encoding: .utf8)
        try "Ortak\n\nbulut".write(to: cloudFile, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(30)], ofItemAtPath: localFile.path)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: cloudFile.path)

        let scanned = expectation(description: "scan")
        nonisolated(unsafe) var files: [NoteVault.CloudFile] = []
        vault.scanCloud { result in
            files = result.files
            scanned.fulfill()
        }
        wait(for: [scanned], timeout: 3)
        XCTAssertEqual(files.map(\.isConflict), [true])
        let changes = ioQueue.sync { vault.apply(files) }
        XCTAssertEqual(changes.count, 1)
        XCTAssertTrue(changes[0].isNew)
        XCTAssertTrue(changes[0].entry.filename.hasPrefix("ortak-cakisma-"))
        XCTAssertEqual(changes[0].entry.content, "Ortak\n\nbulut")
        XCTAssertEqual(try String(contentsOf: localFile, encoding: .utf8), "Ortak\n\nyerel", "yerel sürüm yerinde kalır")
        XCTAssertTrue(CloudMirror.shared.wait(timeout: 2))
        XCTAssertEqual(try String(contentsOf: cloudFile, encoding: .utf8), "Ortak\n\nyerel", "bulutta da yerel sürüm asıl ada yazılır")
        XCTAssertEqual(try String(contentsOf: cloud.appendingPathComponent("writo/\(changes[0].entry.filename)"), encoding: .utf8), "Ortak\n\nbulut")
    }

    func testMarkdownImageScanAndWrite() {
        let text = "Başlık\n![kedi](images/a.png)\nmetin ![satır içi](x.png) kalır\n  ![](<images/b c.jpg> \"width=50%\")  \n![](images/c.png \"ipucu\")" as NSString
        let images = MarkdownImage.scan(text)
        XCTAssertEqual(images.map(\.path), ["images/a.png", "images/b c.jpg", "images/c.png"])
        XCTAssertEqual(images.map(\.alt), ["kedi", "", ""])
        XCTAssertEqual(images.map(\.widthPercent), [nil, 50, nil])
        XCTAssertEqual(text.substring(with: images[0].range), "![kedi](images/a.png)")
        XCTAssertEqual(MarkdownImage.markdown(alt: "", path: "images/b c.jpg", widthPercent: 50), "![](<images/b c.jpg> \"width=50%\")")
        XCTAssertEqual(MarkdownImage.markdown(alt: "kedi", path: "images/a.png", widthPercent: nil), "![kedi](images/a.png)")
        XCTAssertEqual(MarkdownImage.scan("düz metin" as NSString), [])
    }

    func testMarkdownImageSizing() {
        let natural = CGSize(width: 1440, height: 900)
        XCTAssertEqual(MarkdownImage.displaySize(natural: natural, column: 700, widthPercent: nil), CGSize(width: 700, height: 438))
        XCTAssertEqual(MarkdownImage.displaySize(natural: CGSize(width: 120, height: 60), column: 700, widthPercent: nil), CGSize(width: 120, height: 60), "küçük resim büyütülmez")
        XCTAssertEqual(MarkdownImage.displaySize(natural: CGSize(width: 120, height: 60), column: 700, widthPercent: 50), CGSize(width: 350, height: 175), "yüzde seçildiyse tam o genişlik")
        XCTAssertEqual(MarkdownImage.displaySize(natural: CGSize(width: 1200, height: 1600), column: 600, widthPercent: nil, maxHeight: 400), CGSize(width: 300, height: 400), "uzun fotoğraf görünür yüksekliğe sığar")
        XCTAssertEqual(MarkdownImage.displaySize(natural: CGSize(width: 1200, height: 1600), column: 600, widthPercent: 100, maxHeight: 400), CGSize(width: 600, height: 800), "yüzde seçildiyse sınır yok")
        XCTAssertEqual(MarkdownImage.snap(width: 352, column: 700, fitWidth: 700), 50)
        XCTAssertNil(MarkdownImage.snap(width: 695, column: 700, fitWidth: 700), "sığdır genişliğine yakın")
        XCTAssertEqual(MarkdownImage.snap(width: 640, column: 700, fitWidth: 300), 100)
        XCTAssertTrue(MarkdownImage.newFilename(ext: "JPEG").hasSuffix(".jpeg"))
    }

    func testSearchRankAndSnippet() {
        XCTAssertEqual(SearchRank.score(title: "Haftalık rapor", body: "", query: "haftalik"), 0)
        XCTAssertEqual(SearchRank.score(title: "Yeni haftalık rapor", body: "", query: "rapor"), 1)
        XCTAssertEqual(SearchRank.score(title: "Toplantı", body: "bütçe ve rapor", query: "rapor bütçe"), 2)
        XCTAssertNil(SearchRank.score(title: "Toplantı", body: "bütçe", query: "rapor"))
        XCTAssertNil(SearchRank.score(title: "x", body: "y", query: "   "))
        let body = "başlık\n" + String(repeating: "a ", count: 60) + "önemli kelime burada " + String(repeating: "b ", count: 60)
        let snippet = SearchRank.snippet(body, query: "kelime")
        XCTAssertTrue(snippet.contains("kelime"))
        XCTAssertTrue(snippet.hasPrefix("…") && snippet.hasSuffix("…"))
        XCTAssertLessThanOrEqual(snippet.count, 66)
        XCTAssertEqual(SearchRank.snippet("kısa satır\nikinci", query: "ikinci"), "ikinci")
    }

    func testTaskTitleFromNoteLine() {
        XCTAssertEqual(DotoLogic.taskTitle(fromLine: "  - [ ] süt al  "), "süt al")
        XCTAssertEqual(DotoLogic.taskTitle(fromLine: "* fatura öde"), "fatura öde")
        XCTAssertEqual(DotoLogic.taskTitle(fromLine: "2. raporu gönder"), "raporu gönder")
        XCTAssertEqual(DotoLogic.taskTitle(fromLine: "## başlık"), "başlık")
        XCTAssertEqual(DotoLogic.taskTitle(fromLine: "-1 derece"), "-1 derece")
        XCTAssertEqual(DotoLogic.taskTitle(fromLine: "   "), "")
    }

    func testDotoNotesBecomeWritoText() {
        XCTAssertNil(DotoLogic.writoText(for: NoteItem(title: "scratch", content: "  \n ")))
        XCTAssertEqual(DotoLogic.writoText(for: NoteItem(title: "scratch", content: "süt al\n")), "süt al\n")
        XCTAssertEqual(DotoLogic.writoText(for: NoteItem(title: "note 3", content: "bir")), "bir\n")
        XCTAssertEqual(DotoLogic.writoText(for: NoteItem(title: "Fikirler", content: "bir\niki")), "Fikirler\n\nbir\niki\n")
        XCTAssertEqual(DotoLogic.writoText(for: NoteItem(title: "Fikirler", content: "# fikirler\nbir")), "# fikirler\nbir\n")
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
            return true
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
            files = result.files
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
