import AppKit
import Observation
import OKit
import SwiftUI

/// ⌘K: klipler, doto görevleri, noto ve writo notlarında tek arama. Veriler zaten bellekte; her tuşta
/// yeniden hesaplanır (yüzlerce kayıt, milisaniyeler).
@MainActor
@Observable
final class HubSearch {
    static let shared = HubSearch()

    struct Hit: Identifiable, Equatable {
        enum Kind: Int {
            case task, writo, noto, clip

            var label: String {
                switch self {
                case .task: return "doto"
                case .writo: return "writo"
                case .noto: return "noto"
                case .clip: return "clip"
                }
            }
        }

        let id: String
        let kind: Kind
        let title: String
        let detail: String
        let score: Int
        let date: Date
        let target: UUID?
    }

    var query = "" {
        didSet { if query != oldValue { refresh() } }
    }
    private(set) var hits: [Hit] = []
    var selection = 0

    private init() {}

    func reset() {
        query = ""
        hits = []
        selection = 0
    }

    func move(_ delta: Int) {
        guard !hits.isEmpty else { return }
        selection = min(max(0, selection + delta), hits.count - 1)
    }

    func openSelected() {
        guard hits.indices.contains(selection) else { return }
        open(hits[selection])
    }

    func refresh() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            hits = []
            selection = 0
            return
        }
        var found: [Hit] = []

        for task in DotoStore.shared.tasks {
            guard let score = SearchRank.score(title: task.title, body: "", query: text) else { continue }
            let detail = task.isCompleted ? "done" : (task.dueLabel() ?? "")
            found.append(Hit(id: "t" + task.id.uuidString, kind: .task, title: task.title, detail: detail, score: score, date: task.createdAt, target: task.id))
        }

        let writo = WritoStore.shared
        for meta in writo.metas {
            let body = writo.content(of: meta.id)
            guard let score = SearchRank.score(title: meta.displayTitle, body: body, query: text) else { continue }
            var detail = score == 2 ? SearchRank.snippet(body, query: text) : ""
            if meta.isArchived { detail = detail.isEmpty ? "archive" : "archive · " + detail }
            found.append(Hit(id: "w" + meta.id.uuidString, kind: .writo, title: meta.displayTitle, detail: detail, score: score, date: meta.createdAt, target: meta.id))
        }

        let noto = NotoStore.shared.text
        if let score = SearchRank.score(title: "", body: noto, query: text) {
            found.append(Hit(id: "noto", kind: .noto, title: SearchRank.snippet(noto, query: text), detail: "", score: score, date: Date(), target: nil))
        }

        for clip in ClippoStore.shared.items {
            let title = SearchRank.firstLine(clip.content)
            guard let score = SearchRank.score(title: title, body: clip.content, query: text) else { continue }
            let detail = score == 2 ? SearchRank.snippet(clip.content, query: text) : ""
            found.append(Hit(id: "c" + clip.id.uuidString, kind: .clip, title: title, detail: detail, score: score, date: clip.timestamp, target: clip.id))
        }

        found.sort { a, b in
            if a.score != b.score { return a.score < b.score }
            if a.kind != b.kind { return a.kind.rawValue < b.kind.rawValue }
            return a.date > b.date
        }
        let result = Array(found.prefix(40))
        if result != hits { hits = result }
        selection = 0
    }

    func open(_ hit: Hit) {
        let hub = Hub.shared
        switch hit.kind {
        case .clip:
            guard let item = ClippoStore.shared.items.first(where: { $0.id == hit.target }) else { return }
            hub.endSearch()
            ClippoActions.copy(item)
        case .task:
            hub.endSearch()
            hub.tab = .doto
        case .noto:
            hub.endSearch()
            hub.tab = .noto
        case .writo:
            guard let id = hit.target else { return }
            let words = query
            hub.close()
            WritoStore.shared.reveal(id, highlighting: words)
            WritoWindow.shared.show()
        }
    }
}

struct HubSearchView: View {
    @Bindable var search: HubSearch
    let focusToken: Int
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            field
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 8)
            if search.hits.isEmpty {
                VStack(spacing: 6) {
                    Text(search.query.isEmpty ? "search everything" : "nothing found")
                        .font(Typeface.mono(12))
                        .foregroundStyle(Color.oNeutral)
                    Text("clips · doto · noto · writo")
                        .font(Typeface.mono(11, .medium))
                        .foregroundStyle(Color.oNeutral.opacity(0.7))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                results
            }
        }
        .onAppear { focused = true }
        .onChange(of: focusToken) { _, _ in focused = true }
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.oNeutral)
            TextField("", text: $search.query)
                .textFieldStyle(.plain)
                .font(Typeface.mono(12))
                .foregroundStyle(Color.oForeground)
                .focused($focused)
            Text("esc")
                .font(Typeface.mono(10.5))
                .foregroundStyle(Color.oNeutral.opacity(0.7))
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.oField))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.oHairline, lineWidth: 1))
    }

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 2) {
                    ForEach(Array(search.hits.enumerated()), id: \.element.id) { index, hit in
                        SearchRow(hit: hit, isSelected: index == search.selection)
                            .id(hit.id)
                            .onTapGesture { search.open(hit) }
                            .onHover { if $0 { search.selection = index } }
                    }
                }
                .padding(.horizontal, 8)
            }
            .onChange(of: search.selection) { _, index in
                guard search.hits.indices.contains(index) else { return }
                proxy.scrollTo(search.hits[index].id)
            }
        }
    }
}

private struct SearchRow: View {
    let hit: HubSearch.Hit
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(hit.kind.label)
                .font(Typeface.mono(10.5, .medium))
                .foregroundStyle(isSelected ? Color.oBackground.opacity(0.7) : Color.oNeutral)
                .frame(width: 38, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(hit.title.isEmpty ? "—" : hit.title)
                    .font(Typeface.avenir(13.5, .medium))
                    .foregroundStyle(isSelected ? Color.oBackground : Color.oForeground)
                    .lineLimit(1)
                if !hit.detail.isEmpty {
                    Text(hit.detail)
                        .font(Typeface.avenir(11.5))
                        .foregroundStyle(isSelected ? Color.oBackground.opacity(0.75) : Color.oNeutral)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 7).fill(isSelected ? Color.oForeground : Color.clear))
        .contentShape(Rectangle())
    }
}
