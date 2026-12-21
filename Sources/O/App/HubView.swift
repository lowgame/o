import AppKit
import SwiftUI

/// Panelin kökü: üstte sekmeler (clippo · doto · pomo · noto · writo), altta etkin modül.
struct HubView: View {
    let hub: Hub
    let settings: Settings

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                HubTabs(hub: hub, settings: settings)
                Rectangle().fill(Color.oHairline.opacity(0.7)).frame(height: 1)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            if let action = HotKeyCenter.shared.recording {
                RecordingOverlay(action: action)
            }
            if let hud = hub.hud {
                HUDOverlay(kind: hud)
            }
        }
        .background(Color.oBackground.opacity(0.82))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.oHairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private var content: some View {
        if hub.isSearching {
            HubSearchView(search: HubSearch.shared, focusToken: hub.focusToken)
        } else {
            tabContent
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch hub.tab {
        case .clippo: ClippoView(store: ClippoStore.shared, hub: hub)
        case .doto: DotoView(store: DotoStore.shared, hub: hub)
        case .pomo: PomoView(store: PomoStore.shared)
        case .noto: NotoView(store: NotoStore.shared, hub: hub)
        }
    }
}

/// Yeni genel kısayol beklenirken panelin üstünde.
private struct RecordingOverlay: View {
    let action: HotKeyAction

    var body: some View {
        ZStack {
            Color.oBackground.opacity(0.94)
            VStack(spacing: 10) {
                Text("press a shortcut for \(action.label)")
                    .font(Typeface.avenir(14, .medium))
                    .foregroundStyle(Color.oForeground)
                Text("esc cancel  ·  ⌫ turn off")
                    .font(Typeface.mono(11))
                    .foregroundStyle(Color.oNeutral)
            }
        }
        .transition(.opacity)
    }
}

private struct HubTabs: View {
    let hub: Hub
    let settings: Settings

    var body: some View {
        HStack(spacing: 2) {
            ForEach(HubTab.allCases) { tab in
                TabLabel(title: tab.title, isActive: hub.tab == tab, shortcut: "⌘\(tab.rawValue + 1)") {
                    withAnimation(Motion.spring) { hub.tab = tab }
                }
            }
            TabLabel(title: "writo", isActive: false, shortcut: "⌘5") {
                hub.close()
                WritoWindow.shared.show()
            }
            Spacer(minLength: 4)
            if settings.isPinned {
                Button { hub.togglePin() } label: {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.oNeutral)
                        .frame(width: 20, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Sabitlemeyi kaldır")
            }
            MenuDot { NativeMenu.popUp(HubMenu.entries()) }
                .help("Ayarlar (⌘,)")
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
    }
}

private struct TabLabel: View {
    let title: String
    let isActive: Bool
    let shortcut: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Typeface.avenir(12.5, isActive ? .semibold : .medium))
                .foregroundStyle(isActive || hovered ? Color.oForeground : Color.oNeutral)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(isActive ? Color.oField : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(shortcut)
    }
}
