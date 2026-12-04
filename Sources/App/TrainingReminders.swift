import Foundation
import UserNotifications

/// A reminder on each training day at the time you pick for that day, saying what's planned.
enum TrainingReminders {
    private static let prefix = "lift.train."

    /// Default time for a day: early when kickboxing is in the evening, after work otherwise.
    static func defaultMinutes(for day: DayPlan) -> Int {
        if let f = day.fight { return f.time == .evening ? 7 * 60 + 30 : 17 * 60 + 30 }
        return 17 * 60 + 30
    }

    static func minutes(for day: DayPlan, profile: Profile) -> Int {
        profile.reminderTimes?[day.weekday] ?? defaultMinutes(for: day)
    }

    static func schedule(profile: Profile, plan: [DayPlan]) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (1...7).map { prefix + "\($0)" })
        guard profile.remindersOn == true else { return }
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            for day in plan where day.gym != nil || day.zone2 {
                let content = UNMutableNotificationContent()
                if let g = day.gym {
                    content.title = "\(g.name) today"
                    content.body = g.focus + (day.lightLegs ? ". Light version: sparring's close." : ".")
                        + (day.fight.map { " Kickboxing \($0.time == .morning ? "this morning" : "tonight"): keep 6 h between." } ?? "")
                } else {
                    content.title = "Zone 2 today"
                    content.body = "20–40 minutes easy on the bike. Builds your gas tank."
                }
                content.sound = .default
                let m = minutes(for: day, profile: profile)
                var when = DateComponents()
                when.weekday = day.weekday % 7 + 1 // LIFT: 1 = Monday; Calendar: 1 = Sunday
                when.hour = m / 60
                when.minute = m % 60
                let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
                center.add(UNNotificationRequest(identifier: prefix + "\(day.weekday)", content: content, trigger: trigger))
            }
        }
    }

    static func cancelAll() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: (1...7).map { prefix + "\($0)" })
    }
}
