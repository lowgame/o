import AppKit
import SwiftUI
import OKit

struct DotoView: View {
    @Bindable var store: DotoStore
    let hub: Hub

    var body: some View {
        VStack(spacing: 8) {
            topBar
            switch store.section {
            case .tasks:
                TaskInput(focusToken: hub.focusToken)
                    .padding(.horizontal, 16)
                taskList
            case .notes:
                DotoNotesView(store: store, focusToken: hub.focusToken)
            case .history:
                historyList
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    // MARK: Üst çubuk

    private var topBar: some View {
        HStack(spacing: 6) {
            RingDotButton(isActive: store.section == .history) {
                withAnimation(Motion.spring) { store.section = store.section == .history ? .tasks : .history }
            }
            SquareTab(isActive: store.section == .notes) {
                withAnimation(Motion.spring) { store.section = store.section == .notes ? .tasks : .notes }
            }
            Text(sectionLabel)
                .font(Typeface.avenir(12, .medium))
                .foregroundStyle(Color.oNeutral)
                .animation(nil, value: sectionLabel)
            Spacer()
            MenuDot { NativeMenu.popUp(menu) }
        }
        .padding(.horizontal, 12)
    }

    private var sectionLabel: String {
        switch store.section {
        case .history: return "history"
        case .notes: return "notes"
        case .tasks: return store.copiedFeedback ? "copied" : ""
        }
    }

    private var menu: [MenuEntry] {
        [
            .action("Copy to Clipboard (.md)") { store.copyMarkdown() },
            .action("Export to File (.md)…") { store.exportMarkdown() },
            .separator,
            .action("Clear Completed", enabled: store.tasks.contains(where: \.isCompleted)) { store.clearCompleted() },
            .action("Clear History", enabled: !store.deleted.isEmpty) { store.clearHistory() }
        ]
    }

    // MARK: Görevler

    private var taskList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 2) {
                ForEach(store.ordered) { task in
                    TaskRow(task: task)
                }
            }
            .padding(.horizontal, 8)
        }
    }

    // MARK: Geçmiş

    @ViewBuilder
    private var historyList: some View {
        if store.deleted.isEmpty {
            VStack(spacing: 6) {
                Circle().fill(Color.oNeutral.opacity(0.3)).frame(width: 8, height: 8)
                Text("no dismissed tasks").font(Typeface.avenir(12)).foregroundStyle(Color.oNeutral)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 2) {
                    ForEach(store.deleted) { task in
                        HistoryRow(task: task)
                    }
                }
                .padding(.horizontal, 8)
            }
        }
    }
}

// MARK: - Görev girişi

private struct TaskInput: View {
    let focusToken: Int
    @State private var title = ""
    @State private var isRepeat = false
    @State private var dueDays: Int?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(focused ? Color.oForeground : Color.oNeutral.opacity(0.35))
                .frame(width: 10, height: 10)
                .frame(width: 24, height: 24)
            TextField("new task...", text: $title)
                .textFieldStyle(.plain)
                .font(Typeface.avenir(14))
                .tracking(-0.15)
                .foregroundStyle(Color.oForeground)
                .focused($focused)
                .onSubmit(submit)
            Button {
                isRepeat.toggle()
                if isRepeat { dueDays = nil }
            } label: {
                Text("repeat")
                    .font(Typeface.avenir(12.5, isRepeat ? .semibold : .regular))
                    .foregroundStyle(isRepeat ? Color.oForeground : Color.oNeutral)
            }
            .buttonStyle(.plain)
            Button {
                if dueDays != nil {
                    dueDays = nil
                } else {
                    NativeMenu.popUp((1...5).map { days -> MenuEntry in
                        .action("due in \(days)") {
                            dueDays = days
                            isRepeat = false
                        }
                    })
                }
            } label: {
                Text(dueDays.map { "due in \($0)" } ?? "due")
                    .font(Typeface.avenir(12.5, dueDays != nil ? .semibold : .regular))
                    .foregroundStyle(dueDays != nil ? Color.oForeground : Color.oNeutral)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .onAppear { focused = true }
        .onChange(of: focusToken) { _, _ in focused = true }
    }

    private func submit() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        withAnimation(Motion.spring) {
            DotoStore.shared.addTask(trimmed, isRepeat: isRepeat, dueInDays: isRepeat ? nil : dueDays)
        }
        title = ""
        isRepeat = false
        dueDays = nil
    }
}

// MARK: - Satırlar

private struct TaskRow: View {
    let task: TaskItem
    @State private var hovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            TaskDot(isCompleted: task.isCompleted, isRepeat: task.isRepeat) {
                withAnimation(Motion.spring) { DotoStore.shared.toggle(task.id) }
            }
            Text(task.title)
                .font(Typeface.avenir(14))
                .tracking(-0.15)
                .foregroundStyle(task.isCompleted ? Color.oFaint : Color.oForeground)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2.5)
            HStack(spacing: 8) {
                if !task.isCompleted, let due = task.dueLabel() {
                    Text(due)
                        .font(Typeface.avenir(11.5, .medium))
                        .foregroundStyle(Color.oNeutral)
                        .padding(.top, 4)
                }
                Button {
                    withAnimation(Motion.spring) { DotoStore.shared.delete(task.id) }
                } label: {
                    Text("×").font(.system(size: 14, weight: .light)).foregroundStyle(Color.oNeutral)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(hovered ? 1 : 0)
                .allowsHitTesting(hovered)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 7).fill(hovered ? Color.oHover.opacity(0.7) : Color.clear))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }
}

private struct TaskDot: View {
    let isCompleted: Bool
    let isRepeat: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        let color = isCompleted ? Color.oFaint : Color.oForeground
        Button(action: action) {
            ZStack {
                if isRepeat {
                    Circle().strokeBorder(color, lineWidth: 1.2).frame(width: 18, height: 18)
                    Circle().fill(color).frame(width: isCompleted ? 6 : 8, height: isCompleted ? 6 : 8)
                } else {
                    Circle().fill(color).frame(width: isCompleted ? 8 : 12, height: isCompleted ? 8 : 12)
                }
            }
            .scaleEffect(hovered && !isCompleted ? 1.12 : 1)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in withAnimation(Motion.quick) { hovered = inside } }
    }
}

private struct HistoryRow: View {
    let task: TaskItem
    @State private var armed = false
    @State private var arm = ArmTimer()

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(Color.oNeutral.opacity(0.4)).frame(width: 6, height: 6).frame(width: 24, height: 24)
            Text(task.title)
                .font(Typeface.avenir(13.5))
                .foregroundStyle(Color.oNeutral)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2.5)
            Button {
                withAnimation(Motion.spring) { DotoStore.shared.restore(task.id) }
            } label: {
                Text("restore").font(Typeface.avenir(11, .medium)).foregroundStyle(Color.oForeground).frame(height: 24)
            }
            .buttonStyle(.plain)
            Button {
                if armed {
                    arm.cancel()
                    withAnimation(Motion.spring) { DotoStore.shared.purge(task.id) }
                } else {
                    withAnimation(Motion.quick) { armed = true }
                    arm.arm { withAnimation(Motion.quick) { armed = false } }
                }
            } label: {
                Text("×")
                    .font(.system(size: 14, weight: armed ? .bold : .light))
                    .foregroundStyle(armed ? Color.oForeground : Color.oNeutral.opacity(0.6))
                    .scaleEffect(armed ? 1.2 : 1)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
    }
}

private struct SquareTab: View {
    let isActive: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if isActive {
                    RoundedRectangle(cornerRadius: 2.5).fill(Color.oForeground).frame(width: 11, height: 11)
                } else {
                    RoundedRectangle(cornerRadius: 2.5)
                        .strokeBorder(hovered ? Color.oForeground : Color.oNeutral.opacity(0.6), lineWidth: 1.2)
                        .frame(width: 11, height: 11)
                }
            }
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

// MARK: - Notlar

struct DotoNotesView: View {
    @Bindable var store: DotoStore
    let focusToken: Int
    @State private var searching = false
    @State private var query = ""
    @State private var editingID: UUID?
    @State private var editedTitle = ""
    @State private var deleteArmed = false
    @State private var arm = ArmTimer()
    @FocusState private var searchFocused: Bool
    @FocusState private var titleFocused: Bool

    private var shown: [NoteItem] { searching ? store.searchNotes(query) : store.notes }

    var body: some View {
        let notes = shown
        VStack(spacing: 8) {
            if searching { searchBar(count: notes.count) }
            tabBar(notes)
            if notes.isEmpty {
                Text("no notes match '\(query)'")
                    .font(Typeface.avenir(12))
                    .foregroundStyle(Color.oNeutral)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let id = store.activeNoteID {
                PlainTextEditor(
                    documentID: id,
                    initialText: { DotoStore.shared.content(of: id) },
                    font: Typeface.avenirNS(13.5),
                    focusToken: focusToken,
                    onChange: { DotoStore.shared.updateContent(id, $0) }
                )
                .id(store.cloudRevision)
            }
        }
        .padding(.horizontal, 16)
        .onChange(of: query) { _, _ in
            let matches = store.searchNotes(query)
            if let first = matches.first, !matches.contains(where: { $0.id == store.activeNoteID }) {
                store.activeNoteID = first.id
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .dotoFind)) { _ in toggleSearch() }
        .onReceive(NotificationCenter.default.publisher(for: .dotoEscape)) { _ in
            if searching { toggleSearch() }
        }
        .onDisappear { NotesSearchState.isOpen = false }
    }

    private func toggleSearch() {
        withAnimation(Motion.spring) {
            searching.toggle()
            if !searching { query = "" }
        }
        NotesSearchState.isOpen = searching
        if searching { searchFocused = true }
    }

    private func searchBar(count: Int) -> some View {
        HStack(spacing: 8) {
            Circle().fill(Color.oNeutral.opacity(0.6)).frame(width: 4, height: 4)
            TextField("search notes...", text: $query)
                .textFieldStyle(.plain)
                .font(Typeface.avenir(12, .medium))
                .foregroundStyle(Color.oForeground)
                .focused($searchFocused)
            if !query.isEmpty {
                Text("\(count)").font(Typeface.avenir(10.5)).foregroundStyle(Color.oNeutral)
            }
            Button("done") { toggleSearch() }
                .buttonStyle(.plain)
                .font(Typeface.avenir(11, .medium))
                .foregroundStyle(Color.oNeutral)
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.oField))
    }

    private func tabBar(_ notes: [NoteItem]) -> some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(notes) { note in tab(note) }
                    if !searching {
                        Button {
                            let id = store.addNote()
                            beginEditing(id, title: store.notes.last?.title ?? "note")
                        } label: {
                            Text("+").font(.system(size: 13)).foregroundStyle(Color.oNeutral)
                                .frame(width: 22, height: 22).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
            if !searching {
                Button("search") { toggleSearch() }
                    .buttonStyle(.plain)
                    .font(Typeface.avenir(11))
                    .foregroundStyle(Color.oNeutral)
            }
        }
    }

    @ViewBuilder
    private func tab(_ note: NoteItem) -> some View {
        let active = store.activeNoteID == note.id
        if editingID == note.id {
            TextField("tab title", text: $editedTitle)
                .textFieldStyle(.plain)
                .font(Typeface.avenir(12, .medium))
                .foregroundStyle(Color.oForeground)
                .focused($titleFocused)
                .onSubmit { commitTitle(note.id) }
                .onChange(of: titleFocused) { _, focused in if !focused { commitTitle(note.id) } }
                .frame(minWidth: 50, maxWidth: 110)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.oField))
        } else {
            HStack(spacing: 6) {
                Text(note.title)
                    .font(Typeface.avenir(12, active ? .semibold : .regular))
                    .foregroundStyle(active ? Color.oForeground : Color.oNeutral)
                    .lineLimit(1)
                if active && store.notes.count > 1 && !searching {
                    Button {
                        if deleteArmed {
                            arm.cancel()
                            deleteArmed = false
                            withAnimation(Motion.spring) { store.deleteNote(note.id) }
                        } else {
                            deleteArmed = true
                            arm.arm { deleteArmed = false }
                        }
                    } label: {
                        Text("×")
                            .font(.system(size: 12, weight: deleteArmed ? .bold : .light))
                            .foregroundStyle(deleteArmed ? Color.oForeground : Color.oNeutral.opacity(0.6))
                            .frame(width: 14, height: 14)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.oField : Color.clear))
            .contentShape(Rectangle())
            .onTapGesture {
                if active {
                    beginEditing(note.id, title: note.title)
                } else {
                    deleteArmed = false
                    store.activeNoteID = note.id
                }
            }
        }
    }

    private func beginEditing(_ id: UUID, title: String) {
        editingID = id
        editedTitle = title
        DispatchQueue.main.async { titleFocused = true }
    }

    private func commitTitle(_ id: UUID) {
        guard editingID == id else { return }
        store.rename(id, to: editedTitle)
        editingID = nil
    }
}

extension Notification.Name {
    static let dotoFind = Notification.Name("o.doto.find")
    static let dotoEscape = Notification.Name("o.doto.escape")
}

@MainActor
enum DotoActions {
    static func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        if flags == .command, event.charactersIgnoringModifiers == "f" {
            let store = DotoStore.shared
            if store.section != .notes { store.section = .notes }
            DispatchQueue.main.async { NotificationCenter.default.post(name: .dotoFind, object: nil) }
            return true
        }
        if event.keyCode == 53, DotoStore.shared.section == .notes, NotesSearchState.isOpen {
            NotificationCenter.default.post(name: .dotoEscape, object: nil)
            return true
        }
        return false
    }
}

/// Esc'nin önce not aramasını kapatıp kapatmayacağını bilmek için (görünüm durumunun hafif yansıması).
@MainActor
enum NotesSearchState {
    static var isOpen = false
}
