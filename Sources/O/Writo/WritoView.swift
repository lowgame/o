import AppKit
import SwiftUI
import OKit

/// writo penceresinin kökü. Her alt görünüm yalnızca okuduğu alanlar değişince yeniden çizilir.
struct WritoView: View {
    @Bindable var store: WritoStore
    let settings: Settings

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                if store.sidebarVisible {
                    WritoSidebar(store: store, settings: settings)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    Rectangle().fill(Color.oHairline).frame(width: 1).ignoresSafeArea()
                }
                WritoColumn(store: store, settings: settings)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color.oBackground)
            .animation(Motion.spring, value: store.sidebarVisible)

            if let hud = store.hud {
                HUDOverlay(kind: hud).ignoresSafeArea()
            }
        }
        .animation(Motion.quick, value: store.hud)
    }
}

// MARK: - Kenar çubuğu

private struct WritoSidebar: View {
    @Bindable var store: WritoStore
    let settings: Settings
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("", text: $store.query)
                    .textFieldStyle(.plain)
                    .font(Typeface.charter(13.5))
                    .foregroundStyle(Color.oForeground)
                    .focused($searchFocused)
                    .onSubmit { store.searchOrNew() }
                    .onKeyPress(.escape) {
                        if store.query.isEmpty { return .ignored }
                        store.query = ""
                        return .handled
                    }
                if !store.query.isEmpty {
                    Button { store.query = "" } label: {
                        Text("×").font(.system(size: 14)).foregroundStyle(Color.oNeutral)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.oHairline.opacity(0.35))
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .onChange(of: store.searchFocusToken) { _, _ in searchFocused = true }

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(store.filtered) { meta in
                            WritoRow(meta: meta, isSelected: meta.id == store.selectedID)
                                .id(meta.id)
                        }
                        if !store.isViewingArchive && store.query.isEmpty {
                            ForEach(store.cloudPending, id: \.self) { filename in
                                CloudPendingRow(filename: filename)
                            }
                        }
                    }
                }
                .onChange(of: store.selectedID) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }

            Rectangle().fill(Color.oHairline.opacity(0.6)).frame(height: 1)
            footer
        }
        .frame(width: 260)
        .background(Color.oSurface)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button { store.toggleArchiveView() } label: {
                HStack(spacing: 4) {
                    Image(systemName: store.isViewingArchive ? "archivebox.fill" : "archivebox")
                        .font(.system(size: 11.5, weight: store.isViewingArchive ? .semibold : .regular))
                    let archived = store.archivedCount
                    if archived > 0 { Text("\(archived)").font(Typeface.mono(11)) }
                }
                .foregroundStyle(store.isViewingArchive ? Color.oForeground : Color.oNeutral)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(store.isViewingArchive ? "Aktif notlara dön (⇧⌘L)" : "Arşiv (⇧⌘L)")

            Button { settings.cycleTheme() } label: {
                Image(systemName: settings.theme.glyph)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.oNeutral)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Tema: \(settings.theme.title) (⌘D)")

            Button {
                NativeMenu.popUp([
                    .action("Başlangıçta Aç", checked: settings.launchAtLogin) { Settings.shared.toggleLaunchAtLogin() },
                    .separator,
                    .action("iCloud'a Kaydet", key: "s") { WritoStore.shared.saveToCloud() }
                ])
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.oNeutral)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Ayarlar")

            Spacer()
            WritoTotals(store: store)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct WritoTotals: View {
    let store: WritoStore

    var body: some View {
        let chars = WritoStore.format(store.totalChars)
        let words = WritoStore.format(store.totalWords)
        HStack(spacing: 8) {
            Text(chars)
            Text("•").foregroundStyle(Color.oHairline)
            Text(words)
        }
        .font(Typeface.mono(11))
        .foregroundStyle(Color.oNeutral)
        .help("Toplam: \(chars) harf • \(words) kelime")
    }
}

private struct WritoRow: View, Equatable {
    let meta: WritoMeta
    let isSelected: Bool

    var body: some View {
        Button { WritoStore.shared.select(meta.id) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(meta.displayTitle)
                    .font(Typeface.charter(14.5, isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.oBackground : Color.oForeground)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(meta.isConflictCopy ? "conflict" : Self.date(meta.createdAt))
                    .font(Typeface.mono(11))
                    .foregroundStyle(isSelected ? Color.oBackground.opacity(0.7) : Color.oNeutral)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(isSelected ? Color.oForeground : Color.clear)
    }

    private static let currentYear = Calendar.current.component(.year, from: Date())
    private static let short: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("dMMM")
        return formatter
    }()
    private static let long: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("dMMMyyyy")
        return formatter
    }()

    static func date(_ date: Date) -> String {
        Calendar.current.component(.year, from: date) == currentYear ? short.string(from: date) : long.string(from: date)
    }
}

/// Yalnızca iCloud'da olan, henüz bu Mac'e inmemiş not: indirme başlatıldı, inince normal satıra dönüşür.
private struct CloudPendingRow: View {
    let filename: String

    var body: some View {
        Button { WritoStore.shared.reconcileCloud() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text((filename as NSString).deletingPathExtension)
                    .font(Typeface.charter(14.5))
                    .foregroundStyle(Color.oNeutral)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "icloud.and.arrow.down")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.oNeutral)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("iCloud'dan iniyor; inince burada açılır")
    }
}

// MARK: - Editör sütunu

private struct WritoColumn: View {
    let store: WritoStore
    let settings: Settings

    var body: some View {
        VStack(spacing: 0) {
            if !settings.typewriter {
                WritoHeader(store: store)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let meta = store.selected {
                ZStack(alignment: .bottomTrailing) {
                    // Editör önizlemede de yerinde kalır (imleç, kaydırma, geri al korunur); yalnızca gizlenir.
                    WritoEditor(
                        documentID: meta.id,
                        isEditable: !meta.isArchived && !store.previewing,
                        typewriter: settings.typewriter,
                        highlight: store.highlightQuery,
                        focusToken: store.editorFocusToken
                    )
                    .opacity(store.previewing ? 0 : 1)
                    .allowsHitTesting(!store.previewing)
                    if store.previewing {
                        WritoPreview(documentID: meta.id, text: store.content(of: meta.id))
                            .transition(.opacity)
                    }
                    WritoScrollBadge(store: store, settings: settings)
                }
                .animation(Motion.spring, value: store.previewing)
            } else if !store.isViewingArchive && store.isLoaded {
                Button { store.createNote() } label: {
                    Text("⌘N")
                        .font(Typeface.charter(26))
                        .foregroundStyle(Color.oNeutral.opacity(0.4))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Yeni not (⌘N)")
            } else {
                Color.clear
            }
        }
        .background(Color.oBackground)
        .animation(Motion.spring, value: settings.typewriter)
    }
}

private struct WritoHeader: View {
    let store: WritoStore
    @State private var renaming = false
    @State private var draft = ""
    @State private var archiveArmed = false
    @State private var deleteArmed = false
    @State private var arm = ArmTimer()
    @FocusState private var nameFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            if !store.sidebarVisible {
                Button { store.toggleSidebar() } label: {
                    Text("◨").font(.system(size: 15, weight: .medium)).foregroundStyle(Color.oNeutral)
                }
                .buttonStyle(.plain)
                .help("Kenar çubuğunu aç (⌘B)")
            }
            if let meta = store.selected {
                filename(meta)
                Spacer()
                HStack(spacing: 8) {
                    WritoActiveCounts(store: store)
                    Text("•").foregroundStyle(Color.oHairline)
                    if meta.isArchived {
                        iconButton("arrow.uturn.backward", armed: false, help: "Arşivden çıkar (⌥⌘Z)") { store.restoreSelected() }
                        Text("•").foregroundStyle(Color.oHairline)
                        iconButton(deleteArmed ? "trash.fill" : "trash", armed: deleteArmed, help: deleteArmed ? "Kalıcı olarak silmek için tekrar tıkla" : "Kalıcı olarak sil (⇧⌘⌫)") {
                            confirm($deleteArmed) { store.deleteSelectedForever() }
                        }
                    } else {
                        iconButton(archiveArmed ? "archivebox.fill" : "archivebox", armed: archiveArmed, help: archiveArmed ? "Arşivlemek için tekrar tıkla" : "Arşivle (⌘⌫)") {
                            confirm($archiveArmed) { store.archiveSelected() }
                        }
                    }
                    Text("•").foregroundStyle(Color.oHairline)
                    iconButton(store.previewing ? "eye.fill" : "eye", armed: store.previewing, help: nil) { store.togglePreview() }
                }
                .font(Typeface.mono(11))
            } else {
                Spacer()
            }
        }
        .frame(height: 20)
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .background(Color.oBackground)
        .onChange(of: store.selectedID) { _, _ in
            arm.cancel()
            archiveArmed = false
            deleteArmed = false
            renaming = false
        }
        .onChange(of: nameFocused) { _, focused in
            if !focused && renaming { commit() }
        }
    }

    @ViewBuilder
    private func filename(_ meta: WritoMeta) -> some View {
        if renaming {
            TextField("", text: $draft)
                .textFieldStyle(.plain)
                .font(Typeface.mono(11))
                .foregroundStyle(Color.oForeground)
                .frame(maxWidth: 240)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 3).fill(Color.oHairline.opacity(0.5)))
                .focused($nameFocused)
                .onSubmit(commit)
                .onExitCommand { renaming = false }
        } else {
            Button {
                draft = meta.filename.hasSuffix(".md") ? String(meta.filename.dropLast(3)) : meta.filename
                renaming = true
                DispatchQueue.main.async { nameFocused = true }
            } label: {
                Text(meta.filename)
                    .font(Typeface.mono(11))
                    .foregroundStyle(Color.oNeutral)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .buttonStyle(.plain)
            .help("Dosya adını değiştirmek için tıkla")
        }
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { store.rename(to: trimmed) }
        renaming = false
    }

    private func confirm(_ flag: Binding<Bool>, run: @escaping () -> Void) {
        if flag.wrappedValue {
            arm.cancel()
            flag.wrappedValue = false
            withAnimation(Motion.spring) { run() }
        } else {
            withAnimation(Motion.quick) { flag.wrappedValue = true }
            arm.arm { withAnimation(Motion.quick) { flag.wrappedValue = false } }
        }
    }

    private func iconButton(_ symbol: String, armed: Bool, help: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(armed ? Color.oForeground : Color.oNeutral)
                .frame(width: 20, height: 20)
                .background(RoundedRectangle(cornerRadius: 3).fill(armed ? Color.oHairline.opacity(0.6) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help ?? "")
    }
}

/// Her tuşta yalnızca bu küçük görünüm yeniden çizilir.
private struct WritoActiveCounts: View {
    let store: WritoStore

    var body: some View {
        HStack(spacing: 8) {
            Text("\(store.activeChars)")
            Text("•").foregroundStyle(Color.oHairline)
            Text("\(store.activeWords)")
        }
        .foregroundStyle(Color.oNeutral)
    }
}

private struct WritoScrollBadge: View {
    let store: WritoStore
    let settings: Settings

    var body: some View {
        HStack(spacing: 12) {
            if settings.typewriterUses < 3 && !settings.typewriter && store.activeParagraphs > 3 {
                Button { store.toggleTypewriter() } label: {
                    Text("⌘T")
                        .font(Typeface.mono(11))
                        .foregroundStyle(Color.oNeutral)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.oHairline.opacity(0.6)))
                }
                .buttonStyle(.plain)
                .help("Daktilo modu (⌘T)")
                .transition(.opacity)
            }
            Text("\(store.scrollPercent)%")
                .font(Typeface.mono(11))
                .foregroundStyle(Color.oNeutral)
        }
        .padding(.trailing, 24)
        .padding(.bottom, 16)
    }
}
