import AppKit
import SwiftUI
import OKit

struct PomoView: View {
    @Bindable var store: PomoStore

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                RingDotButton(isActive: store.showHistory) {
                    withAnimation(Motion.spring) { store.showHistory.toggle() }
                }
                Text(store.showHistory ? "history" : "")
                    .font(Typeface.avenir(12, .medium))
                    .foregroundStyle(Color.oNeutral)
                Spacer()
                MenuDot {
                    NativeMenu.popUp([
                        .action("Reset Today's Sessions", enabled: store.todayFocusCount > 0) { PomoStore.shared.resetToday() }
                    ])
                }
            }
            .padding(.horizontal, 12)

            if store.showHistory {
                PomoHistory(days: store.days)
                    .transition(.opacity)
            } else {
                timer
                    .transition(.opacity)
                Spacer(minLength: 0)
                SessionDots(count: store.todayFocusCount, isActive: store.mode == .focus && store.isRunning, total: PomoLedger.duration(store.todayFocusSeconds))
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private var timer: some View {
        VStack(spacing: 16) {
            ModeSwitch(mode: store.mode) { next in
                withAnimation(Motion.spring) { store.switchMode(next) }
            }
            Text(store.displayTime)
                .font(Typeface.avenir(58, .bold))
                .monospacedDigit()
                .foregroundStyle(Color.oForeground)
                .contentTransition(.numericText(countsDown: true))
                .animation(Motion.quick, value: store.remaining)
                .frame(height: 64)
            if let task = store.focusTask {
                FocusTaskLabel(title: task.title) { withAnimation(Motion.spring) { store.unlinkTask() } }
                    .transition(.opacity)
            }
            HStack(spacing: 14) {
                if !store.isIdle {
                    CircleButton(symbol: "arrow.counterclockwise", size: 40, weight: .medium, prominent: false) {
                        withAnimation(Motion.spring) { store.reset() }
                    }
                    .transition(.scale.combined(with: .opacity))
                }
                CircleButton(symbol: store.isRunning ? "pause.fill" : "play.fill", size: 48, weight: .semibold, prominent: true, nudge: store.isRunning ? 0 : 1.5) {
                    withAnimation(Motion.spring) { store.toggle() }
                }
            }
            .frame(height: 48)
        }
        .padding(.top, 4)
    }
}

/// Odaklanılan doto görevi; × bağı koparır (görev kalır).
private struct FocusTaskLabel: View {
    let title: String
    let unlink: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(Typeface.avenir(12.5, .medium))
                .foregroundStyle(Color.oNeutral)
                .lineLimit(1)
            Button(action: unlink) {
                Text("×").font(.system(size: 12, weight: .light)).foregroundStyle(Color.oNeutral)
                    .frame(width: 16, height: 16).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hovered ? 1 : 0)
            .help("Görevle bağı kaldır")
        }
        .frame(maxWidth: 280)
        .onHover { hovered = $0 }
    }
}

private struct ModeSwitch: View {
    let mode: TimerMode
    let select: (TimerMode) -> Void

    var body: some View {
        HStack(spacing: 6) {
            segment(.focus) {
                ZStack {
                    Circle().strokeBorder(tint(.focus), lineWidth: 1.5).frame(width: 20, height: 20)
                    Circle().fill(tint(.focus)).frame(width: 6, height: 6)
                }
            }
            segment(.rest) {
                Image(systemName: mode == .rest ? "cup.and.saucer.fill" : "cup.and.saucer")
                    .font(.system(size: 16))
                    .foregroundStyle(tint(.rest))
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.oField))
    }

    private func tint(_ value: TimerMode) -> Color {
        mode == value ? .oForeground : .oNeutral.opacity(0.7)
    }

    private func segment<Content: View>(_ value: TimerMode, @ViewBuilder content: () -> Content) -> some View {
        Button { select(value) } label: {
            content()
                .frame(width: 48, height: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(mode == value ? Color.oHover : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(value == .focus ? "focus (25m) · 1" : "rest (5m) · 2")
    }
}

private struct CircleButton: View {
    let symbol: String
    let size: CGFloat
    let weight: Font.Weight
    let prominent: Bool
    var nudge: CGFloat = 0
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 18 : 16, weight: weight))
                .foregroundStyle(prominent ? Color.oForeground : Color.oNeutral)
                .offset(x: nudge)
                .frame(width: size, height: size)
                .background(Circle().fill(hovered ? Color.oHairline : Color.oField))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

private struct SessionDots: View {
    let count: Int
    let isActive: Bool
    let total: String

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                ForEach(slots, id: \.index) { slot in
                    if slot.index == 4 { Spacer().frame(width: 4) }
                    dot(filled: slot.filled, active: slot.active)
                }
            }
            Spacer()
            if count > 0 {
                HStack(spacing: 6) {
                    Text("\(count)").font(Typeface.avenir(12, .semibold)).foregroundStyle(Color.oForeground)
                    Text("·").foregroundStyle(Color.oNeutral.opacity(0.5))
                    Text(total).font(Typeface.avenir(12)).foregroundStyle(Color.oNeutral).monospacedDigit()
                }
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 24)
    }

    private var slots: [(index: Int, filled: Bool, active: Bool)] {
        if count <= 8 {
            let total = min(8, max(4, (count / 4 + 1) * 4))
            return (0..<total).map { ($0, $0 < count, $0 == count && isActive) }
        }
        let position = count % 4
        let cycleDone = position == 0 && !isActive
        return (0..<4).map { ($0, cycleDone || $0 < position, !cycleDone && $0 == position && isActive) }
    }

    @ViewBuilder
    private func dot(filled: Bool, active: Bool) -> some View {
        ZStack {
            if filled {
                Circle().fill(Color.oForeground)
            } else if active {
                Circle().strokeBorder(Color.oForeground, lineWidth: 1.4)
                Circle().fill(Color.oForeground).frame(width: 3.5, height: 3.5)
            } else {
                Circle().strokeBorder(Color.oNeutral.opacity(0.45), lineWidth: 1.4)
            }
        }
        .frame(width: 11, height: 11)
    }
}

private struct PomoHistory: View {
    let days: [PomoDay]

    var body: some View {
        VStack(spacing: 10) {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 10) {
                    ForEach(days) { day in row(day) }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 4)
            }
            let count = days.reduce(0) { $0 + $1.count }
            if count > 0 {
                HStack(spacing: 6) {
                    Text("total").font(Typeface.avenir(11)).foregroundStyle(Color.oNeutral)
                    Circle().fill(Color.oForeground).frame(width: 6, height: 6)
                    Text("× \(count)").font(Typeface.avenir(11, .semibold)).foregroundStyle(Color.oForeground)
                    Text("·").foregroundStyle(Color.oNeutral.opacity(0.5))
                    Text(PomoLedger.duration(days.reduce(0) { $0 + $1.seconds }))
                        .font(Typeface.avenir(11)).foregroundStyle(Color.oNeutral).monospacedDigit()
                }
            }
        }
    }

    private func row(_ day: PomoDay) -> some View {
        let isToday = day.label == "today"
        return HStack(spacing: 10) {
            Text(day.label)
                .font(Typeface.avenir(12, isToday ? .semibold : .regular))
                .foregroundStyle(isToday ? Color.oForeground : Color.oNeutral)
                .frame(width: 72, alignment: .leading)
            HStack(spacing: 5) {
                if day.count == 0 {
                    Circle().strokeBorder(Color.oNeutral.opacity(0.4), lineWidth: 1.2).frame(width: 7, height: 7)
                } else if day.count <= 4 {
                    ForEach(0..<day.count, id: \.self) { _ in
                        Circle().fill(Color.oForeground).frame(width: 7, height: 7)
                    }
                } else {
                    Circle().fill(Color.oForeground).frame(width: 7, height: 7)
                    Text("× \(day.count)").font(Typeface.avenir(11.5, .semibold)).foregroundStyle(Color.oForeground)
                }
            }
            Spacer()
            Text(day.count > 0 ? PomoLedger.duration(day.seconds) : "–")
                .font(Typeface.avenir(11.5))
                .foregroundStyle(Color.oNeutral)
                .monospacedDigit()
        }
        .frame(height: 18)
    }
}

@MainActor
enum PomoActions {
    static func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        let store = PomoStore.shared
        if flags == .command, event.charactersIgnoringModifiers == "r" {
            withAnimation(Motion.spring) { store.reset() }
            return true
        }
        guard flags.isEmpty else { return false }
        switch event.keyCode {
        case 49: // boşluk
            withAnimation(Motion.spring) { store.toggle() }
            return true
        case 18: // 1
            withAnimation(Motion.spring) { store.switchMode(.focus) }
            return true
        case 19: // 2
            withAnimation(Motion.spring) { store.switchMode(.rest) }
            return true
        case 4: // h
            withAnimation(Motion.spring) { store.showHistory.toggle() }
            return true
        default:
            return false
        }
    }
}
