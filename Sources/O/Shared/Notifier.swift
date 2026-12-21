import Foundation
import UserNotifications

/// Sessiz sistem bildirimleri (doto son tarihleri, pomo seans sonu). İzin yalnızca ilk gerektiğinde istenir.
final class Notifier: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = Notifier()

    private var authorized = false
    private var requested = false

    private var center: UNUserNotificationCenter? {
        guard Bundle.main.bundleURL.pathExtension == "app", Bundle.main.bundleIdentifier != nil else { return nil }
        return UNUserNotificationCenter.current()
    }

    func prepare() {
        center?.delegate = self
    }

    private func withAuthorization(_ body: @escaping @Sendable (UNUserNotificationCenter) -> Void) {
        guard let center else { return }
        if authorized || requested {
            body(center)
            return
        }
        requested = true
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            self?.authorized = granted
            if granted { body(center) }
        }
    }

    func post(title: String, body: String, id: String = UUID().uuidString, after seconds: TimeInterval = 0.1, sound: Bool = false) {
        withAuthorization { center in
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = sound ? .default : nil
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(0.1, seconds), repeats: false)
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    func cancel(ids: [String]) {
        guard let center else { return }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}
