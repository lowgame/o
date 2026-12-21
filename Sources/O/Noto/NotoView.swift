import AppKit
import SwiftUI

struct NotoView: View {
    let store: NotoStore
    let hub: Hub

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                NotoCounts(store: store)
                Spacer()
                SendButton(enabled: store.hasContent) { store.sendToWrito() }
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .frame(height: 30)

            PlainTextEditor(
                documentID: NotoStore.documentID,
                initialText: { NotoStore.shared.text },
                font: Typeface.charterNS(15),
                placeholder: "one page. ⌘↩ sends it to writo, ⇧⌘↩ turns a line into a doto task.",
                focusToken: hub.focusToken,
                onChange: { NotoStore.shared.update($0) }
            )
            .id(store.revision)
            .padding(.horizontal, 16)
        }
        .padding(.top, 6)
        .padding(.bottom, 12)
    }
}

/// Her tuşta yalnızca bu küçük görünüm yeniden çizilir.
private struct NotoCounts: View {
    let store: NotoStore

    var body: some View {
        HStack(spacing: 8) {
            Text("\(store.chars)")
            Text("•").foregroundStyle(Color.oHairline)
            Text("\(store.words)")
        }
        .font(Typeface.mono(11))
        .foregroundStyle(Color.oNeutral)
    }
}

private struct SendButton: View {
    let enabled: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text("send to writo")
                    .font(Typeface.avenir(12, .medium))
                Text("⌘↩")
                    .font(Typeface.mono(10.5))
                    .foregroundStyle(Color.oNeutral)
            }
            .foregroundStyle(enabled && hovered ? Color.oForeground : (enabled ? Color.oForeground.opacity(0.8) : Color.oNeutral.opacity(0.5)))
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6).fill(enabled && hovered ? Color.oField : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hovered = $0 }
        .help("Sayfayı writo'ya yeni not olarak aktar (⌘↩)")
    }
}

@MainActor
enum NotoActions {
    static func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        guard event.keyCode == 36 || event.keyCode == 76 else { return false }
        if flags == .command {
            NotoStore.shared.sendToWrito()
            return true
        }
        if flags == [.command, .shift] {
            if let textView = Hub.shared.panelWindow?.firstResponder as? NSTextView {
                NotoStore.shared.sendLinesToDoto(textView)
            } else {
                NSSound.beep()
            }
            return true
        }
        return false
    }
}
