import Foundation
import SwiftUI

/// All of the user's data, saved as JSON in Application Support. No account, no server.
@MainActor
final class Store: ObservableObject {
    @Published private(set) var profile: Profile?
    @Published private(set) var sessions: [WorkoutSession] = []
    @Published private(set) var checks: [MorningCheck] = []
    @Published private(set) var healthFights: [FightLoad] = []
    @Published private(set) var plan: [DayPlan] = []

    private let dir: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir = base.appendingPathComponent("LIFT", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        profile = read("profile.json")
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
    }

    func add(_ s: WorkoutSession) {
        sessions.append(s)
        sessions.sort { $0.start < $1.start }
        write(sessions, "sessions.json")
    }

    func update(_ s: WorkoutSession) {
        guard let i = sessions.firstIndex(where: { $0.id == s.id }) else { return }
        sessions[i] = s
        write(sessions, "sessions.json")
    }

    func delete(_ s: WorkoutSession) {
        sessions.removeAll { $0.id == s.id }
        write(sessions, "sessions.json")
    }

    func saveCheck(_ c: MorningCheck) {
        checks.removeAll { $0.id == c.id || Calendar.current.isDate($0.date, inSameDayAs: c.date) }
        checks.append(c)
        checks.sort { $0.date < $1.date }
        checks = Array(checks.suffix(120))
        write(checks, "checks.json")
    }

    func setHealthFights(_ f: [FightLoad]) { healthFights = f }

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
        return Load.fightLoads(health: healthFights, profile: profile)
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
