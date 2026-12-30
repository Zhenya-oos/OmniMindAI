import UIKit
import UserNotifications

@MainActor
final class OmniNotifications: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static var onTap: (() -> Void)?
    static var onToken: ((String?) -> Void)?
    static var pendingOpen = false

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Self.onToken?(deviceToken.map { String(format: "%02x", $0) }.joined())
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Self.onToken?(nil)
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor in
            if let action = Self.onTap { action() } else { Self.pendingOpen = true }
            completionHandler()
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    private static let prefix = "omni5."
    private static var update: Task<Void, Never>?
    static func rebuild(_ state: OmniState, onError: @escaping () -> Void) {
        let previous = update
        previous?.cancel()
        update = Task { @MainActor in
            await previous?.value
            guard !Task.isCancelled else { return }
            let center = UNUserNotificationCenter.current()
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
            guard !Task.isCancelled, state.options.alerts, !state.options.paused else { return }
            let planned = state.reminders.filter { $0.active && $0.next > Date() }.sorted { $0.next < $1.next }
            var deferred = [(Date, UNNotificationRequest)]()
            for item in planned.prefix(60) {
                if Task.isCancelled { return }
                let content = UNMutableNotificationContent()
                content.title = state.options.display
                content.body = item.suggestion ? "Вернёмся к отложенной теме?" : "Пришло время напоминания. Открой центр активности."
                content.sound = .default
                let repeating = item.cadence != .once
                var parts: Set<Calendar.Component> = [.hour, .minute, .second]
                if item.cadence == .weekly { parts.insert(.weekday) }
                if !repeating { parts.formUnion([.year, .month, .day]) }
                let trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents(parts, from: item.next), repeats: repeating)
                // Never fire a calendar repeat before its requested start date.
                let delayed = repeating && (trigger.nextTriggerDate() ?? item.next) < item.next.addingTimeInterval(-1)
                func once(_ date: Date) -> UNCalendarNotificationTrigger {
                    UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second], from: date), repeats: false)
                }
                if delayed {
                    for n in 1...14 {
                        guard let date = Calendar.current.date(byAdding: .day, value: n * item.cadence.days, to: item.next) else { continue }
                        let key = prefix + item.id.uuidString + ".\(n)"
                        deferred.append((date, UNNotificationRequest(identifier: key, content: content, trigger: once(date))))
                    }
                }
                let actual = delayed ? once(item.next) : trigger
                let req = UNNotificationRequest(identifier: prefix + item.id.uuidString, content: content, trigger: actual)
                do { try await center.add(req) }
                catch { if !Task.isCancelled { onError() } }
            }
            // Refresh on next activation. Keep slots for all first occurrences.
            for (_, req) in deferred.sorted(by: { $0.0 < $1.0 }).prefix(max(0, 60 - planned.count)) {
                if Task.isCancelled { return }
                do { try await center.add(req) }
                catch { if !Task.isCancelled { onError() } }
            }
        }
    }
}
