import Foundation
import WidgetKit

extension TodaySnapshot {
    /// The week as planned, plus today's coach call, for the widget.
    static func make(profile: Profile, plan: [DayPlan], advice: TodayAdvice, readiness: Int?, cut: CutStatus?) -> TodaySnapshot {
        var days: [String: Day] = [:]
        for d in plan {
            // LIFT's weekday 1 = Monday; Calendar's 1 = Sunday.
            let key = String(d.weekday % 7 + 1)
            if let g = d.gym {
                days[key] = Day(title: g.name, detail: d.lightLegs ? "Light version · " + g.focus : g.focus,
                                symbol: g.symbol, isTraining: true)
            } else if d.zone2 {
                days[key] = Day(title: "Zone 2 cardio", detail: "20–40 min easy", symbol: SessionType.zone2.symbol, isTraining: true)
            } else if let f = d.fight {
                days[key] = Day(title: "Kickboxing", detail: "\(f.intensity.name) · \(f.time.name.lowercased())",
                                symbol: "figure.kickboxing", isTraining: false)
            } else {
                days[key] = Day(title: "Rest day", detail: "Walk, stretch, sleep", symbol: "bed.double.fill", isTraining: false)
            }
        }
        let today = advice.title.isEmpty ? nil : Day(
            title: advice.title,
            detail: advice.session.map { advice.mode == .normal ? $0.focus : advice.mode.label + " · " + $0.focus } ?? advice.message,
            symbol: advice.session?.symbol ?? "bed.double.fill",
            isTraining: advice.session != nil)
        return TodaySnapshot(made: Date(), days: days, today: today, readiness: readiness,
                             fightDate: profile.fightDate.flatMap { $0 > Date() ? $0 : nil },
                             cutLine: cut.map { $0.headline })
    }

    static func installReload() {
        TodaySnapshotIO.onWrite = { WidgetCenter.shared.reloadAllTimelines() }
    }
}
