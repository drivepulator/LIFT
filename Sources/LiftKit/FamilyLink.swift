import Foundation

/// The shared file the family apps (FIGHT, LIFT) read and write in their common App Group.
/// Each app owns one entry and only ever rewrites its own. FIGHT has the same format in its
/// FamilyLink.swift; keep the two in step. Apple Health stays the fallback
/// when the group isn't available (for example, a build signed without the App Group).
struct FamilyFile: Codable, Hashable {
    var version = 1
    var apps: [String: FamilyEntry] = [:]
}

struct FamilyEntry: Codable, Hashable {
    var app: String
    var updated: Date
    /// 0–100, the readiness both apps share.
    var readiness: Int?
    var check: FamilyCheck?
    var fightDate: Date?
    /// The last few weeks of sessions, newest last.
    var sessions: [FamilySession] = []
    /// The latest weigh-in typed into this app (kg) and when it was taken. Readings imported from
    /// Apple Health or from the other app are never sent, so nothing echoes back and forth.
    var bodyWeight: Double?
    var bodyWeightDate: Date?
}

struct FamilyCheck: Codable, Hashable {
    var date: Date
    var sleepHours: Double?
    var soreness: Int?
    var legsSore: Bool?
    var restingHR: Int?
    var hrv: Double?
}

struct FamilySession: Codable, Hashable {
    enum Kind: String, Codable { case gym, kickboxing, sparring }
    var date: Date
    var minutes: Double
    var kind: Kind
    var rpe: Double
    var averageHR: Int?
    /// Legs were trained hard (gym leg day, sparring).
    var legs: Bool
    /// Training load in the shared TRIMP / session-RPE units, when the app worked it out.
    var load: Double?
    /// Hard by the sending app's own rule (it has the full data); the other app uses it as sent.
    var hard: Bool?
}

enum FamilyLink {
    static let groupID = "group.com.shon.family"
    static let fileName = "family.json"
    static let lift = "lift"
    static let fight = "fight"

    /// LIFT's own entry: the last 28 days of gym sessions, today's check and readiness.
    static func entry(profile: Profile, sessions: [WorkoutSession], check: MorningCheck?,
                      readiness: Int?, now: Date = Date()) -> FamilyEntry {
        let from = now.addingTimeInterval(-28 * 86_400)
        let recent = sessions.filter { $0.start >= from }.map { s in
            FamilySession(date: s.start, minutes: s.minutes, kind: .gym, rpe: s.rpe ?? Load.defaultRPE(s),
                          averageHR: s.averageHR, legs: s.sessionType.hasLegs, load: Load.gymLoad(s, profile: profile),
                          hard: Load.isHard(s, profile: profile))
        }
        let c = check.map { FamilyCheck(date: $0.date, sleepHours: $0.sleepHours, soreness: $0.soreness,
                                        legsSore: $0.legsSore, restingHR: $0.restingHR,
                                        hrv: $0.hrvMethod == "rmssd" ? $0.hrv : nil) }
        return FamilyEntry(app: lift, updated: now, readiness: readiness, check: c,
                           fightDate: profile.fightDate, sessions: recent)
    }

    /// Replaces our entry and keeps everyone else's.
    static func merged(_ file: FamilyFile?, with entry: FamilyEntry) -> FamilyFile {
        var f = file ?? FamilyFile()
        f.apps[entry.app] = entry
        return f
    }

    /// Kickboxing sessions: FIGHT's own first (it worked out their load from the full heart-rate
    /// trace), then Apple Health workouts on days FIGHT has nothing (another app or a watch).
    /// FIGHT also saves its sessions to Health, so the same session never counts twice.
    static func fights(_ entry: FamilyEntry?, health: [FightLoad], calendar: Calendar = .current) -> [FightLoad] {
        let fight = (entry?.sessions ?? [])
            .filter { $0.kind != .gym }
            .map { FightLoad(date: $0.date, minutes: $0.minutes, averageHR: $0.averageHR, rpe: $0.rpe,
                             fromHealth: true, isSparring: $0.kind == .sparring, load: $0.load, hard: $0.hard) }
        let covered = Set(fight.map { calendar.startOfDay(for: $0.date) })
        return (fight + health.filter { !covered.contains(calendar.startOfDay(for: $0.date)) }).sorted { $0.date < $1.date }
    }

    /// FIGHT's morning check, if it's from today and LIFT has none.
    static func importedCheck(_ entry: FamilyEntry?, own: MorningCheck?, now: Date = Date(),
                              calendar: Calendar = .current) -> MorningCheck? {
        guard own == nil, let c = entry?.check, calendar.isDate(c.date, inSameDayAs: now) else { return nil }
        var m = MorningCheck()
        m.date = c.date
        m.sleepHours = c.sleepHours
        m.soreness = c.soreness
        m.legsSore = c.legsSore ?? false
        m.restingHR = c.restingHR
        m.hrv = c.hrv
        m.hrvMethod = c.hrv == nil ? nil : "rmssd"
        return m
    }

    /// A fight date FIGHT knows about that LIFT should taper for, if it's new and still ahead.
    static func newFightDate(_ entry: FamilyEntry?, profile: Profile, now: Date = Date()) -> Date? {
        guard let d = entry?.fightDate, d > now else { return nil }
        if let mine = profile.fightDate, abs(mine.timeIntervalSince(d)) < 3_600 { return nil }
        return d
    }
}
