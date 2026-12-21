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
                if let seconds = task.focusSeconds, seconds > 0 {
                    Text(PomoLedger.duration(seconds))
                        .font(Typeface.mono(11))
                        .foregroundStyle(Color.oNeutral)
                        .padding(.top, 4.5)
                        .help("Bu göreve odaklanılan süre")
                }
                if !task.isCompleted, let due = task.dueLabel() {
                    Text(due)
                        .font(Typeface.avenir(11.5, .medium))
                        .foregroundStyle(Color.oNeutral)
                        .padding(.top, 4)
                }
                if !task.isCompleted {
                    let isFocused = PomoStore.shared.focusTask?.id == task.id
                    RingDotButton(isActive: isFocused, ring: 12, dot: 3.5) {
                        PomoStore.shared.focus(on: task)
                        withAnimation(Motion.spring) { Hub.shared.tab = .pomo }
                    }
                    .opacity(hovered || isFocused ? 1 : 0)
                    .allowsHitTesting(hovered || isFocused)
                    .help("Bu göreve odaklan (pomo)")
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

@MainActor
enum DotoActions {
    static func handle(_ event: NSEvent) -> Bool { false }
}
