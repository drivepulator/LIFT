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
    /// Body-weight readings from you, Apple Health and FIGHT.
    @Published private(set) var weighIns: [WeighIn] = []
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
        weighIns = read("weighins.json") ?? []
        replan()
    }

    var isSetUp: Bool { profile != nil }

    // MARK: Writing

    func saveProfile(_ p: Profile) {
        profile = p
        write(p, "profile.json")
        replan()
        publishFamily()
        rescheduleReminders()
    }

    // MARK: Body weight

    /// Adds readings and keeps the profile's body weight at the smoothed latest, so strength
    /// levels and bodyweight lifts stay right.
    func addWeighIns(_ new: [WeighIn]) {
        guard !new.isEmpty else { return }
        let merged = BodyWeight.merge(weighIns, new)
        guard merged != weighIns else { return }
        weighIns = merged
        write(weighIns, "weighins.json")
        if var p = profile, let now = BodyWeight.current(weighIns) {
            let rounded = (now * 10).rounded() / 10
            if abs(rounded - p.bodyWeight) >= 0.1 { p.bodyWeight = rounded; saveProfile(p) }
        }
    }

    func logWeight(_ kg: Double) {
        addWeighIns([WeighIn(date: Date(), kg: (kg * 10).rounded() / 10, source: .manual)])
    }

    var cut: CutStatus? {
        guard let profile else { return nil }
        return WeightCut.status(profile: profile, weighIns: weighIns)
    }

    // MARK: Backup and coach report

    func backup() -> Backup {
        Backup(exported: Date(), profile: profile, sessions: sessions, checks: checks, weighIns: weighIns)
    }

    /// Writes a backup file to a temporary folder for the share sheet.
    func backupFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(Backup.fileName())
        try backup().encoded().write(to: url, options: .atomic)
        return url
    }

    /// Replaces everything with a backup's contents.
    func restore(_ b: Backup) {
        profile = b.profile
        sessions = b.sessions.sorted { $0.start < $1.start }
        checks = b.checks.sorted { $0.date < $1.date }
        weighIns = b.weighIns.sorted { $0.date < $1.date }
        if let p = profile { write(p, "profile.json") }
        write(sessions, "sessions.json")
        write(checks, "checks.json")
        write(weighIns, "weighins.json")
        replan()
        publishFamily()
        rescheduleReminders()
    }

    func coachReport(days: Int = 28) -> CoachReport? {
        guard let profile else { return nil }
        let recent = recentReadiness
        return CoachReport.build(profile: profile, sessions: sessions, checks: checks, weighIns: weighIns,
                                 fights: fights, plan: plan,
                                 averageReadiness: recent.isEmpty ? nil : recent.reduce(0, +) / recent.count,
                                 recentReadiness: recent, days: days)
    }

    // MARK: Widget and reminders

    /// Today's plan for the home-screen widget.
    func publishWidget() {
        guard familyLinkEnabled, let profile else { return }
        TodaySnapshotIO.write(TodaySnapshot.make(profile: profile, plan: plan, advice: advice,
                                                 readiness: todayCheck == nil ? nil : readiness.score, cut: cut))
    }

    func rescheduleReminders() {
        guard familyLinkEnabled, let profile else { return }
        TrainingReminders.schedule(profile: profile, plan: plan)
    }

    func add(_ s: WorkoutSession) {
        sessions.append(s)
        sessions.sort { $0.start < $1.start }
        write(sessions, "sessions.json")
        publishFamily()
        publishWidget()
    }

    func update(_ s: WorkoutSession) {
        guard let i = sessions.firstIndex(where: { $0.id == s.id }) else { return }
        sessions[i] = s
        write(sessions, "sessions.json")
        publishFamily()
    }

    func delete(_ s: WorkoutSession) {
        sessions.removeAll { $0.id == s.id }
        write(sessions, "sessions.json")
        publishFamily()
        publishWidget()
    }

    func saveCheck(_ c: MorningCheck) {
        checks.removeAll { $0.id == c.id || Calendar.current.isDate($0.date, inSameDayAs: c.date) }
        checks.append(c)
        checks.sort { $0.date < $1.date }
        checks = Array(checks.suffix(120))
        write(checks, "checks.json")
        publishFamily()
        publishWidget()
    }

    func setHealthFights(_ f: [FightLoad]) { healthFights = f }

    // MARK: Family link (FIGHT)

    var familyLinkActive: Bool { familyLinkEnabled && FamilyLinkIO.isAvailable }

    /// Reads FIGHT's entry, takes over its fight date and today's check if LIFT has none, then publishes ours.
    func syncFamily() {
        guard familyLinkActive else { return }
        let file = FamilyLinkIO.read()
        family = file?.apps[FamilyLink.fight]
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
        let shared = FamilyLink.weighIns(file)
        if !shared.isEmpty { addWeighIns(shared) }
        publishFamily()
        publishWidget()
    }

    private func publishFamily() {
        guard familyLinkActive, let p = profile else { return }
        var e = FamilyLink.entry(profile: p, sessions: sessions, check: todayCheck, readiness: readiness.score)
        if let own = BodyWeight.latestOwn(weighIns) {
            e.bodyWeight = own.kg
            e.bodyWeightDate = own.date
        }
        e.upcoming = FamilyLink.upcoming(plan: plan)
        FamilyLinkIO.write(e)
    }

    func resetAll() {
        for f in ["profile.json", "sessions.json", "checks.json", "weighins.json", "draft.json"] {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(f))
        }
        profile = nil; sessions = []; checks = []; weighIns = []; plan = []
        TrainingReminders.cancelAll()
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
        let logged = FamilyLink.fights(family, health: healthFights)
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
        let form: Double? = sessions.isEmpty && fights.isEmpty ? nil : days.last?.form
        return Readiness.compute(form: form, check: todayCheck, history: checks,
                                 hoursSinceHard: profile.map { Coach.hoursSinceHard(sessions: sessions, fights: fights, profile: $0, now: Date()) } ?? nil)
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
                           readiness: readiness, check: todayCheck, cut: cut)
    }

    var ratings: [Strength.LiftRating] {
        guard let profile else { return [] }
        return Strength.ratings(sessions, profile: profile)
    }

    func lastSession(of type: SessionType) -> WorkoutSession? {
        sessions.last { $0.sessionType == type }
    }

    // MARK: Files

    /// Reads a data file. A file that exists but can't be read is copied aside first
    /// (name.damaged-<date>.json), so the next save can't overwrite the only copy.
    private func read<T: Decodable>(_ name: String) -> T? {
        let url = dir.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        do {
            return try dec.decode(T.self, from: data)
        } catch {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let base = (name as NSString).deletingPathExtension
            try? FileManager.default.copyItem(at: url, to: dir.appendingPathComponent("\(base).damaged-\(stamp).json"))
            return nil
        }
    }

    private func write<T: Encodable>(_ value: T, _ name: String) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(value) else { return }
        try? data.write(to: dir.appendingPathComponent(name), options: [.atomic])
    }
}
