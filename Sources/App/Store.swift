import Foundation
import SwiftUI

/// All of the user's data, saved as JSON in Application Support. No account, no server.
@MainActor
final class Store: ObservableObject {
    @Published private(set) var profile: Profile? {
        didSet { Units.current = profile?.units ?? .kg }
    }
    @Published private(set) var sessions: [WorkoutSession] = []
    @Published private(set) var checks: [MorningCheck] = []
    @Published private(set) var healthFights: [FightLoad] = []
    @Published private(set) var plan: [DayPlan] = []
    /// FIGHT's entry in the shared family file (nil when there's no App Group or FIGHT hasn't written yet).
    @Published private(set) var family: FamilyEntry?

    private let dir: URL
    /// Off in screenshot mode so sample data never reaches the real shared file.
    var familyLinkEnabled = true

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir = base.appendingPathComponent("LIFT", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        profile = read("profile.json")
        Units.current = profile?.units ?? .kg
        sessions = read("sessions.json") ?? []
        checks = read("checks.json") ?? []
        replan()
    }

    var isSetUp: Bool { profile != nil }

    // MARK: Writing

    func saveProfile(_ p: Profile) {
        profile = p
        write(p, "profile.json")
        replan()
        publishFamily()
    }

    func add(_ s: WorkoutSession) {
        sessions.append(s)
        sessions.sort { $0.start < $1.start }
        write(sessions, "sessions.json")
        publishFamily()
    }

    func update(_ s: WorkoutSession) {
        guard let i = sessions.firstIndex(where: { $0.id == s.id }) else { return }
        sessions[i] = s
        write(sessions, "sessions.json")
    }

    func delete(_ s: WorkoutSession) {
        sessions.removeAll { $0.id == s.id }
        write(sessions, "sessions.json")
        publishFamily()
    }

    func saveCheck(_ c: MorningCheck) {
        checks.removeAll { $0.id == c.id || Calendar.current.isDate($0.date, inSameDayAs: c.date) }
        checks.append(c)
        checks.sort { $0.date < $1.date }
        checks = Array(checks.suffix(120))
        write(checks, "checks.json")
        publishFamily()
    }

    func setHealthFights(_ f: [FightLoad]) { healthFights = f }

    // MARK: Family link (FIGHT)

    var familyLinkActive: Bool { familyLinkEnabled && FamilyLinkIO.isAvailable }

    /// Reads FIGHT's entry, takes over its fight date and today's check if LIFT has none, then publishes ours.
    func syncFamily() {
        guard familyLinkActive else { return }
        family = FamilyLinkIO.read()?.apps[FamilyLink.fight]
        if let p = profile, let d = FamilyLink.newFightDate(family, profile: p) {
            var q = p; q.fightDate = d
            profile = q
            write(q, "profile.json")
            replan()
        }
        if let c = FamilyLink.importedCheck(family, own: todayCheck) {
            checks.append(c)
            write(checks, "checks.json")
        }
        publishFamily()
    }

    private func publishFamily() {
        guard familyLinkActive, let p = profile else { return }
        FamilyLinkIO.write(FamilyLink.entry(profile: p, sessions: sessions, check: todayCheck, readiness: readiness.score))
    }

    func resetAll() {
        for f in ["profile.json", "sessions.json", "checks.json", "draft.json"] {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(f))
        }
        profile = nil; sessions = []; checks = []; plan = []
    }

    // MARK: Crash recovery

    func saveDraft(_ d: WorkoutDraft) { write(d, "draft.json") }
    func loadDraft() -> WorkoutDraft? { read("draft.json") }
    func clearDraft() { try? FileManager.default.removeItem(at: dir.appendingPathComponent("draft.json")) }

    // MARK: Derived

    private func replan() {
        plan = profile.map(WeekPlanner.plan) ?? []
    }

    var fights: [FightLoad] {
        guard let profile else { return [] }
        let logged = healthFights + FamilyLink.fights(family, health: healthFights)
        return Load.fightLoads(health: logged, profile: profile)
    }

    var loadDays: [Load.Day] {
        guard let profile else { return [] }
        return Load.days(sessions: sessions, fights: fights, profile: profile)
    }

    var todayCheck: MorningCheck? {
        checks.last { Calendar.current.isDateInToday($0.date) }
    }

    var readiness: Readiness {
        let days = loadDays
        let form: Double? = sessions.isEmpty && healthFights.isEmpty ? nil : days.last?.form
        return Readiness.compute(form: form, check: todayCheck, history: checks,
                                 hoursSinceHard: Coach.hoursSinceHard(sessions: sessions, fights: fights, now: Date()))
    }

    /// Readiness on each morning check of the last week, for the deload check.
    var recentReadiness: [Int] {
        let cal = Calendar.current
        let days = loadDays
        let from = Date().addingTimeInterval(-7 * 86_400)
        return checks.filter { $0.date >= from }.map { c in
            let form = days.last { cal.isDate($0.date, inSameDayAs: c.date) }?.form
            return Readiness.compute(form: form, check: c, history: checks.filter { $0.date < c.date },
                                     hoursSinceHard: nil).score
        }
    }

    var advice: TodayAdvice {
        guard let profile else { return TodayAdvice(title: "", message: "") }
        return Coach.today(profile: profile, plan: plan, sessions: sessions, fights: fights,
                           readiness: readiness, check: todayCheck)
    }

    var ratings: [Strength.LiftRating] {
        guard let profile else { return [] }
        return Strength.ratings(sessions, profile: profile)
    }

    func lastSession(of type: SessionType) -> WorkoutSession? {
        sessions.last { $0.sessionType == type }
    }

    // MARK: Files

    private func read<T: Decodable>(_ name: String) -> T? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(T.self, from: data)
    }

    private func write<T: Encodable>(_ value: T, _ name: String) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(value) else { return }
        try? data.write(to: dir.appendingPathComponent(name), options: [.atomic])
    }
}
