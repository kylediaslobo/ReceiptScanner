import Foundation
import UserNotifications

/// The reminder on the 1st of each month to export and clear out old receipts. Nothing is deleted
/// automatically, so this is what prompts the person to do it themselves.
///
/// There are two parts: a notification from the phone at 09:00 on the 1st, which needs the
/// person's permission, and a message inside the app the first time it's opened in a new month,
/// which doesn't (see `ReceiptListView`).
enum MonthlyReminder {
    /// The setting's key in UserDefaults. On unless switched off.
    static let enabledKey = "monthly_reminder"
    /// The last month the in-app message was shown for, as year * 100 + month.
    static let lastShownKey = "monthly_reminder_shown"

    private static let identifier = "monthly-cleanup"

    /// Asks for permission the first time, then sets the notification for the 1st of every month.
    /// False when notifications aren't allowed for the app.
    @discardableResult
    static func schedule() async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }

        let content = UNMutableNotificationContent()
        content.title = "A new month"
        content.body = "Export last month's claim form and photos, then delete the receipts you no longer need."
        content.sound = .default

        var firstOfTheMonth = DateComponents()
        firstOfTheMonth.day = 1
        firstOfTheMonth.hour = 9
        let trigger = UNCalendarNotificationTrigger(dateMatching: firstOfTheMonth, repeats: true)
        do {
            // Adding a request with the same identifier replaces the old one.
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            return true
        } catch {
            return false
        }
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}
