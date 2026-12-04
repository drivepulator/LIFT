import WidgetKit
import SwiftUI

private let accent = Color(red: 41 / 255.0, green: 121 / 255.0, blue: 255 / 255.0)

struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: TodaySnapshot?
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: Date(), snapshot: .placeholder) }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(TodayEntry(date: Date(), snapshot: context.isPreview ? .placeholder : (TodaySnapshotIO.read() ?? .placeholder)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date()
        let snap = TodaySnapshotIO.read()
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))
        // One entry now and one at midnight, so tomorrow's plan shows without opening the app.
        let entries = [TodayEntry(date: now, snapshot: snap), TodayEntry(date: midnight, snapshot: snap)]
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
    }
}

struct LiftTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LiftToday", provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color(red: 30 / 255.0, green: 30 / 255.0, blue: 30 / 255.0) }
        }
        .configurationDisplayName("Today")
        .description("Today's session, readiness and your next fight.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct TodayWidgetView: View {
    let entry: TodayEntry
    @Environment(\.widgetFamily) private var family

    private var day: TodaySnapshot.Day? { entry.snapshot?.day(at: entry.date) }
    private var readiness: Int? {
        guard let s = entry.snapshot, Calendar.current.isDate(s.made, inSameDayAs: entry.date) else { return nil }
        return s.readiness
    }
    private var fightDays: Int? {
        guard let f = entry.snapshot?.fightDate, f > entry.date else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: entry.date),
                                               to: Calendar.current.startOfDay(for: f)).day
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(day.map { "\($0.title)" } ?? "Open LIFT")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("LIFT · TODAY").font(.caption2.weight(.heavy))
                Text(day?.title ?? "Open LIFT").font(.headline).lineLimit(1)
                Text(day?.detail ?? "to set up your week").font(.caption).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(spacing: 14) {
                main
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 8) {
                    if let r = readiness { stat("\(r)", "readiness") }
                    if let d = fightDays { stat("\(d)", d == 1 ? "day to fight" : "days to fight") }
                    if let c = entry.snapshot?.cutLine { Text(c).font(.caption.weight(.semibold)).foregroundStyle(.orange) }
                }
            }
            .foregroundStyle(.white)
        default:
            main.foregroundStyle(.white)
        }
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: day?.symbol ?? "dumbbell.fill").foregroundStyle(accent)
                Text("TODAY").font(.caption2.weight(.heavy)).foregroundStyle(accent)
                if family == .systemSmall, let r = readiness {
                    Spacer(minLength: 0)
                    Text("\(r)").font(.caption.weight(.heavy).monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Text(day?.title ?? "Open LIFT").font(.headline.weight(.bold)).lineLimit(2).minimumScaleFactor(0.8)
            Text(day?.detail ?? "Set up your week to see it here.").font(.caption).foregroundStyle(.secondary).lineLimit(3)
            Spacer(minLength: 0)
            if family == .systemSmall, let d = fightDays {
                Text("\(d) days to fight").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(value).font(.system(size: 24, weight: .heavy, design: .rounded).monospacedDigit())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}
