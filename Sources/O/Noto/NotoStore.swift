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
        file.pullFromCloud { cloud in
            MainActor.assumeIsolated {
                let store = NotoStore.shared
                guard store.edits == 0, cloud != store.text else { return }
                store.text = cloud
                store.recount()
                store.revision += 1
            }
        }
    }

    func update(_ new: String) {
        text = new
        edits += 1
        recount()
        saver.schedule { NotoStore.shared.file.save(NotoStore.shared.text) }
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
