import Foundation

public enum FamilyAppId: String, CaseIterable, Identifiable, Sendable {
    case clippo = "clippo"
    case doto = "doto"
    case pomo = "pomo"
    case writo = "writo"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .clippo: return "clippo"
        case .doto: return "doto"
        case .pomo: return "pomo"
        case .writo: return "writo"
        }
    }

    public var title: String {
        switch self {
        case .clippo: return "Clippo"
        case .doto: return "Doto"
        case .pomo: return "Pomo"
        case .writo: return "Writo"
        }
    }

    public var tagline: String {
        switch self {
        case .clippo: return "Pano geçmişi & yöneticisi"
        case .doto: return "Minimalist görevler & notlar"
        case .pomo: return "Akışkan odak zamanlayıcı"
        case .writo: return "Dikkatsiz yazı & düşünce alanı"
        }
    }

    public var bundleIdentifier: String {
        switch self {
        case .clippo: return "com.clippo.app"
        case .doto: return "com.doto.app"
        case .pomo: return "com.pomo.app"
        case .writo: return "com.writo.app"
        }
    }

    public var applicationURL: URL {
        switch self {
        case .clippo: return URL(fileURLWithPath: "/Applications/Clippo.app")
        case .doto: return URL(fileURLWithPath: "/Applications/doto.app")
        case .pomo: return URL(fileURLWithPath: "/Applications/pomo.app")
        case .writo: return URL(fileURLWithPath: "/Applications/Writo.app")
        }
    }

    public var iconSymbol: String {
        switch self {
        case .clippo: return "doc.on.clipboard"
        case .doto: return "checklist"
        case .pomo: return "timer"
        case .writo: return "pencil.and.outline"
        }
    }

    public var shortcutNumber: String {
        switch self {
        case .clippo: return "1"
        case .doto: return "2"
        case .pomo: return "3"
        case .writo: return "4"
        }
    }

    public var toggleNotificationName: String {
        "family.o.\(rawValue).toggle"
    }
}

public struct FamilyAppStatus: Equatable, Sendable {
    public let app: FamilyAppId
    public var isInstalled: Bool
    public var isRunning: Bool
    public var liveStat: String

    public init(app: FamilyAppId, isInstalled: Bool = false, isRunning: Bool = false, liveStat: String = "") {
        self.app = app
        self.isInstalled = isInstalled
        self.isRunning = isRunning
        self.liveStat = liveStat
    }
}
