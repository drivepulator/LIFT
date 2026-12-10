import Foundation

/// One body-weight reading.
struct WeighIn: Codable, Hashable, Identifiable {
    enum Source: String, Codable {
        case manual, health, fight, feast
        var label: String {
            switch self {
            case .manual: return "you"
            case .health: return "Apple Health"
            case .fight: return "FIGHT"
            case .feast: return "FEAST"
            }
        }
    }
    var id = UUID()
    var date: Date
    var kg: Double
    var source: Source
}

enum BodyWeight {
    /// Adds readings, one per source per day, newest kept. Returns the merged, sorted list.
    static func merge(_ old: [WeighIn], _ new: [WeighIn], calendar: Calendar = .current) -> [WeighIn] {
        var out = old
        for w in new where w.kg > 25 && w.kg < 300 {
            if let i = out.firstIndex(where: { $0.source == w.source && calendar.isDate($0.date, inSameDayAs: w.date) }) {
                if w.date >= out[i].date { out[i] = WeighIn(id: out[i].id, date: w.date, kg: w.kg, source: w.source) }
            } else {
                out.append(w)
            }
        }
        return Array(out.sorted { $0.date < $1.date }.suffix(400))
    }

    /// Smoothed current weight: the average of the last 7 days of readings (day-to-day water
    /// swings are 1–2 %, so one reading can mislead).
    static func current(_ w: [WeighIn], now: Date = Date()) -> Double? {
        guard let last = w.max(by: { $0.date < $1.date }) else { return nil }
        let week = w.filter { $0.date > last.date.addingTimeInterval(-7 * 86_400) && $0.date <= now }
        return week.isEmpty ? last.kg : week.map(\.kg).reduce(0, +) / Double(week.count)
    }

    /// Change per week as a fraction of body weight, from a straight-line fit over `days`.
    static func weeklyRate(_ w: [WeighIn], days: Double = 21, now: Date = Date()) -> Double? {
        let pts = w.filter { $0.date > now.addingTimeInterval(-days * 86_400) && $0.date <= now }
        guard pts.count >= 3, let first = pts.first?.date, let last = pts.last?.date,
              last.timeIntervalSince(first) >= 6 * 86_400 else { return nil }
        let xs = pts.map { $0.date.timeIntervalSince(first) / (7 * 86_400) }
        let ys = pts.map(\.kg)
        let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
        let den = zip(xs, xs).map { ($0 - mx) * ($1 - mx) }.reduce(0, +)
        guard den > 0 else { return nil }
        let slope = zip(xs, ys).map { ($0 - mx) * ($1 - my) }.reduce(0, +) / den
        return slope / my
    }

    /// The latest reading typed into LIFT: the one shared with FIGHT (Health and FIGHT's own
    /// readings stay out, so nothing echoes back).
    static func latestOwn(_ w: [WeighIn]) -> WeighIn? {
        w.filter { $0.source == .manual }.max { $0.date < $1.date }
    }

    /// True when it's been a week since the last reading.
    static func due(_ w: [WeighIn], now: Date = Date()) -> Bool {
        guard let last = w.map(\.date).max() else { return true }
        return now.timeIntervalSince(last) > 7 * 86_400
    }
}

/// Making weight for a fight. Strength holds up well in a deficit if the weights stay heavy and
/// volume comes down a little (Helms 2014; Murphy & Koehler 2022). Losing more than about 1 % of body
/// weight a week starts to cost muscle and strength (Garthe 2011), so LIFT eases off when you're faster.
struct CutStatus: Hashable {
    let current: Double
    let target: Double
    let daysLeft: Int
    /// Fraction of body weight per week, negative when losing. nil until there's a trend.
    let rate: Double?

    var toGo: Double { max(0, current - target) }
    /// Needed loss per week as a fraction of body weight.
    var neededRate: Double { daysLeft > 0 ? toGo / current / (Double(daysLeft) / 7) : 0 }
    var tooFast: Bool { (rate ?? 0) < -0.01 }
    var onWeight: Bool { toGo <= 0.1 }

    var headline: String {
        if onWeight { return "On weight" }
        return Units.current.text(toGo) + " to go"
    }

    var advice: String {
        if onWeight { return "You're on weight. Keep lifting as planned and hold it there." }
        if tooFast { return "You're dropping more than 1 % a week. Same weights, one set fewer, until it slows." }
        if neededRate > 0.015 {
            return "That's more than 1.5 % a week. Talk to your coach: a bigger cut costs strength and power."
        }
        return "Keep the weights heavy and eat enough protein. Aim to lose 0.5–1 % a week."
    }
}

enum WeightCut {
    static func status(profile: Profile, weighIns: [WeighIn], now: Date = Date()) -> CutStatus? {
        guard let target = profile.weighInTarget, let fight = profile.fightDate, fight > now else { return nil }
        let current = BodyWeight.current(weighIns, now: now) ?? profile.bodyWeight
        let days = Int(fight.timeIntervalSince(now) / 86_400)
        guard days <= 84 else { return nil }
        return CutStatus(current: current, target: target, daysLeft: days, rate: BodyWeight.weeklyRate(weighIns, now: now))
    }
}
