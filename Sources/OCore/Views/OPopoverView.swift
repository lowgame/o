import SwiftUI

@MainActor
public struct OPopoverView: View {
    @ObservedObject var appManager: AppManager
    @ObservedObject var cloudSyncManager: CloudSyncManager
    @ObservedObject var launchManager: LaunchAtLoginManager
    let onClose: () -> Void

    @State private var hoveredApp: FamilyAppId? = nil
    @State private var showSettingsPopover: Bool = false
    @Environment(\.colorScheme) var colorScheme

    public init(
        appManager: AppManager = .shared,
        cloudSyncManager: CloudSyncManager = .shared,
        launchManager: LaunchAtLoginManager = .shared,
        onClose: @escaping () -> Void = {}
    ) {
        self.appManager = appManager
        self.cloudSyncManager = cloudSyncManager
        self.launchManager = launchManager
        self.onClose = onClose
    }

    private var activeCount: Int {
        FamilyAppId.allCases.filter { appManager.checkIsRunning($0) }.count
    }

    public var body: some View {
        ZStack {
            VStack(spacing: 12) {
                // MARK: - Header
                HStack(spacing: 8) {
                    Text("o")
                        .font(OTheme.charterFont(size: 20, weight: .semibold))
                        .foregroundStyle(OTheme.foreground)

                    Text("family")
                        .font(OTheme.fontMeta)
                        .foregroundStyle(OTheme.neutral)
                        .padding(.top, 4)

                    Spacer()

                    Text("\(activeCount)/4")
                        .font(OTheme.fontMeta)
                        .foregroundStyle(OTheme.neutral)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(OTheme.microBorder.opacity(0.35))
                        .clipShape(RoundedRectangle(cornerRadius: 4))

                    Button(action: {
                        cloudSyncManager.saveAllToiCloud()
                    }) {
                        Image(systemName: "icloud.and.arrow.up")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(OTheme.foreground)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Tümünü iCloud'a Kaydet (⌘S)")

                    Button(action: {
                        showSettingsPopover.toggle()
                    }) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(showSettingsPopover ? OTheme.foreground : OTheme.neutral)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showSettingsPopover, arrowEdge: .top) {
                        VStack(alignment: .leading, spacing: 10) {
                            Button(action: {
                                launchManager.toggle()
                            }) {
                                HStack(spacing: 8) {
                                    Image(systemName: launchManager.isEnabled ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 12))
                                        .foregroundStyle(OTheme.foreground)
                                    Text("Başlangıçta Aç")
                                        .font(OTheme.fontBody)
                                        .foregroundStyle(OTheme.foreground)
                                }
                            }
                            .buttonStyle(.plain)

                            Divider()
                                .background(OTheme.microBorder)

                            Button(action: {
                                if activeCount == 4 {
                                    appManager.terminateAll()
                                } else {
                                    appManager.launchAll()
                                }
                                showSettingsPopover = false
                            }) {
                                HStack(spacing: 8) {
                                    Image(systemName: activeCount == 4 ? "stop.circle" : "play.circle")
                                        .font(.system(size: 12))
                                        .foregroundStyle(OTheme.foreground)
                                    Text(activeCount == 4 ? "Tümünü Kapat" : "Tümünü Başlat")
                                        .font(OTheme.fontBody)
                                        .foregroundStyle(OTheme.foreground)
                                }
                            }
                            .buttonStyle(.plain)

                            Divider()
                                .background(OTheme.microBorder)

                            Button(action: {
                                NSApplication.shared.terminate(nil)
                            }) {
                                HStack(spacing: 8) {
                                    Image(systemName: "power")
                                        .font(.system(size: 12))
                                        .foregroundStyle(OTheme.neutral)
                                    Text("o'dan Çık")
                                        .font(OTheme.fontBody)
                                        .foregroundStyle(OTheme.neutral)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .frame(width: 175)
                        .background(OTheme.background)
                    }
                    .help("Ayarlar")
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)

                // Divider
                Rectangle()
                    .fill(OTheme.microBorder.opacity(0.4))
                    .frame(height: 1)
                    .padding(.horizontal, 12)

                // MARK: - App Cards List
                VStack(spacing: 6) {
                    ForEach(FamilyAppId.allCases) { app in
                        let status = appManager.statuses[app] ?? FamilyAppStatus(app: app)
                        let isHovered = hoveredApp == app

                        Button(action: {
                            appManager.toggleApp(app)
                        }) {
                            HStack(spacing: 10) {
                                // Status Dot (filled = running, hollow = stopped)
                                Circle()
                                    .fill(status.isRunning ? OTheme.foreground : Color.clear)
                                    .overlay(
                                        Circle()
                                            .stroke(status.isRunning ? OTheme.foreground : OTheme.neutral.opacity(0.5), lineWidth: 1.2)
                                    )
                                    .frame(width: 7, height: 7)

                                // App Name
                                Text(app.displayName)
                                    .font(OTheme.fontBodyBold)
                                    .foregroundStyle(OTheme.foreground)

                                Spacer()

                                // Live Stat / Tagline
                                Text(status.liveStat.isEmpty ? app.tagline : status.liveStat)
                                    .font(OTheme.fontMeta)
                                    .foregroundStyle(OTheme.neutral)
                                    .lineLimit(1)

                                // Shortcut Number Badge
                                Text(app.shortcutNumber)
                                    .font(OTheme.fontMono)
                                    .foregroundStyle(isHovered ? OTheme.foreground : OTheme.neutral)
                                    .frame(width: 16, height: 16)
                                    .background(OTheme.microBorder.opacity(isHovered ? 0.6 : 0.25))
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .liquidGlassCard(isHovered: isHovered, cornerRadius: 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            withAnimation(OTheme.spring) {
                                hoveredApp = hovering ? app : nil
                            }
                        }
                        .contextMenu {
                            Button(status.isRunning ? "Aç / Göster" : "Başlat") {
                                appManager.toggleApp(app)
                            }
                            if status.isRunning {
                                Button("Kapat (\(app.displayName))") {
                                    appManager.terminateApp(app)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)

                // Divider
                Rectangle()
                    .fill(OTheme.microBorder.opacity(0.4))
                    .frame(height: 1)
                    .padding(.horizontal, 12)

                // MARK: - Footer
                HStack(spacing: 8) {
                    Text("1-4: Aç • ⌘S: iCloud • Esc: Kapat")
                        .font(OTheme.fontMeta)
                        .foregroundStyle(OTheme.neutral.opacity(0.7))

                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
            .frame(width: 290)
            .liquidGlassWindow(cornerRadius: 14)

            // MARK: - iCloud Save Micro-HUD Feedback Overlay
            if cloudSyncManager.isSavedToCloudOverlayVisible {
                ZStack {
                    (colorScheme == .dark ? Color.black : Color.white).opacity(0.85)
                        .edgesIgnoringSafeArea(.all)

                    VStack(spacing: 8) {
                        Image(systemName: "icloud.fill")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? Color.white : Color.black)

                        Text("all saved to icloud")
                            .font(OTheme.charterFont(size: 14, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? Color.white : Color.black)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(colorScheme == .dark ? Color.black : Color.white)
                            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.6 : 0.2), radius: 20, x: 0, y: 6)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(OTheme.microBorder, lineWidth: 1)
                    )
                }
                .transition(.opacity)
                .zIndex(1000)
            }
        }
        .animation(OTheme.spring, value: cloudSyncManager.isSavedToCloudOverlayVisible)
    }
}
