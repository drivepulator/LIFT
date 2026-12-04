import Foundation

/// What the home-screen widget shows, written by the app into the shared App Group folder.
/// Holds the whole week so the widget stays right even if the app isn't opened for days.
struct TodaySnapshot: Codable, Hashable {
    struct Day: Codable, Hashable {
        var title: String
        var detail: String
        var symbol: String
        var isTraining: Bool
    }

    var made: Date
    /// Keyed by Calendar weekday ("1" = Sunday … "7" = Saturday).
    var days: [String: Day]
    /// The coach's call for the day it was made (readiness, swaps, taper).
    var today: Day?
    var readiness: Int?
    var fightDate: Date?
    var cutLine: String?

    /// Today's line: the coach's call if it was made today, otherwise the plan.
    func day(at date: Date, calendar: Calendar = .current) -> Day? {
        if calendar.isDate(made, inSameDayAs: date), let today { return today }
        return days[String(calendar.component(.weekday, from: date))]
    }

    static let placeholder = TodaySnapshot(
        made: Date(),
        days: [:],
        today: Day(title: "Upper A", detail: "Chest and back, bench focus", symbol: "figure.strengthtraining.traditional", isTraining: true),
        readiness: 78, fightDate: nil, cutLine: nil)
}

enum TodaySnapshotIO {
    static let groupID = "group.com.shon.family"
    static let fileName = "lift-today.json"

    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)?.appendingPathComponent(fileName)
    }

    static func read() -> TodaySnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(TodaySnapshot.self, from: data)
    }

    /// Writes the file; the app then asks WidgetKit to reload.
    static func write(_ s: TodaySnapshot) {
        guard let url else { return }
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        guard let data = try? e.encode(s) else { return }
        if (try? Data(contentsOf: url)) == data { return }
        try? data.write(to: url, options: .atomic)
        onWrite?()
    }

    /// Set by the app to reload widget timelines after a write.
    static var onWrite: (() -> Void)?
}
