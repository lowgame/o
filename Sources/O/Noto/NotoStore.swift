import AppKit
import Observation
import OKit


/// noto: tek sayfalık hızlı not. ~/Library/Application Support/noto/noto.md + iCloud Drive/noto/noto.md.
/// Metin gözlem dışında tutulur; yazarken yalnızca küçük sayaç yeniden çizilir.
@MainActor
@Observable
final class NotoStore {
    static let shared = NotoStore()
    static let documentID = UUID()

    /// Editörün metni baştan yüklemesi gerektiğinde artar (iCloud'dan gelen sürüm, writo'ya aktarım).
    private(set) var revision = 0
    private(set) var words = 0
    private(set) var chars = 0

    @ObservationIgnored private(set) var text = ""
    @ObservationIgnored private let file = TextFile(folder: "noto", file: "noto.md")
    @ObservationIgnored private let saver = Debouncer(delay: 0.5)
    @ObservationIgnored private var edits = 0

    private init() {}

    var hasContent: Bool { words > 0 }

    func start() {
        text = file.load() ?? ""
        recount()
        syncFromCloud()
    }

    /// Açılışta ve iCloud'da noto değiştiğinde. İki Mac'te aynı anda yazıldıysa buradaki sayfa kalır,
    /// diğer Mac'in sayfası kaybolmasın diye writo'ya not olarak gider.
    func syncFromCloud() {
        let snapshot = edits
        file.pullFromCloud { cloud in
            MainActor.assumeIsolated {
                let store = NotoStore.shared
                guard cloud != store.text else { return true }
                guard store.edits == snapshot, !store.saver.isPending else {
                    if !cloud.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { WritoStore.shared.importNote(cloud) }
                    return false
                }
                store.text = cloud
                store.recount()
                store.revision += 1
                return true
            }
        }
    }

    func update(_ new: String) {
        text = new
        edits += 1
        recount()
        saver.schedule { NotoStore.shared.file.save(NotoStore.shared.text) }
    }

    /// Sayfayı tümüyle değiştirir ve editörü yeniden yükler (geliştirme kancaları için).
    func replaceAll(_ new: String) {
        update(new)
        revision += 1
    }

    /// Sayfayı writo'ya yeni not olarak taşır ve noto'yu boşaltır.
    func sendToWrito() {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        WritoStore.shared.importNote(content + "\n")
        saver.cancel()
        text = ""
        edits += 1
        recount()
        file.save("")
        revision += 1
        Hub.shared.flash(.sent)
    }

    /// İmlecin bulunduğu satırı (ya da seçimin kapsadığı satırları) doto görevi yapar ve sayfadan çıkarır.
    /// Metin görünümü üzerinden değiştirildiği için ⌘Z ile geri alınabilir.
    func sendLinesToDoto(_ textView: NSTextView) {
        let string = textView.string as NSString
        let selection = textView.selectedRange()
        let range = string.lineRange(for: selection)
        let titles = string.substring(with: range)
            .components(separatedBy: .newlines)
            .map(DotoLogic.taskTitle(fromLine:))
            .filter { !$0.isEmpty }
        guard !titles.isEmpty else {
            NSSound.beep()
            return
        }
        for title in titles {
            DotoStore.shared.addTask(title, isRepeat: false, dueInDays: nil)
        }
        if textView.shouldChangeText(in: range, replacementString: "") {
            textView.replaceCharacters(in: range, with: "")
            textView.didChangeText()
        }
        Hub.shared.flash(.toDoto(titles.count))
    }

    private func recount() {
        let newWords = WritoText.wordCount(text)
        let newChars = WritoText.charCount(text)
        if newWords != words { words = newWords }
        if newChars != chars { chars = newChars }
    }

    func flush(force: Bool = false) {
        if force {
            saver.cancel()
            file.save(text)
        } else {
            saver.flush()
        }
    }
}
