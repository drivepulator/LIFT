import Foundation
import ActivityKit
import UserNotifications
import SwiftUI

/// One exercise in a live session.
struct WorkoutItem: Codable, Identifiable, Hashable {
    var planned: PlannedExercise
    var warmups: [SetTarget]
    var target: SetTarget
    var done: [LoggedSet] = []
    var effortAsked = false
    /// Weight for the next set after an easy or tough one (autoregulation). nil = as last set.
    var nextWeight: Double?
    var id: String { planned.exerciseID }

    var exercise: Exercise { ExerciseLibrary.get(planned.exerciseID) ?? ExerciseLibrary.all[0] }
    var warmupsDone: Int { done.filter(\.isWarmup).count }
    var workDone: Int { done.filter { !$0.isWarmup }.count }
    var isComplete: Bool { workDone >= planned.sets }
    var inWarmup: Bool { warmupsDone < warmups.count }
}

/// Everything needed to resume a session after a crash.
struct WorkoutDraft: Codable {
    var id: UUID
    var start: Date
    var type: SessionType
    var mode: SessionMode
    var items: [WorkoutItem]
    var index: Int
    var hr: [HRSample]
}

@MainActor
final class LiveWorkout: ObservableObject {
    let id: UUID
    let start: Date
    let type: SessionType
    let mode: SessionMode

    @Published var items: [WorkoutItem]
    @Published var index: Int = 0
    /// The values the Done button will log. Pre-filled; the user nudges them only if needed.
    @Published var weight: Double = 0
    @Published var reps: Int = 0
    @Published private(set) var restEnd: Date?
    @Published private(set) var restReadyByHR = false
    /// Set after the last set of an exercise: ask Easy / Good / Max once.
    @Published var effortPrompt: Int?
    @Published private(set) var now = Date()
    /// The general warm-up shown before the first set (nil when done, skipped or not needed).
    @Published var warmup: [String]?
    /// Why the weight just changed between sets, e.g. "Easy: up 2.5 kg".
    @Published private(set) var adjustNote: String?
    private let units: WeightUnit

    private(set) var hr: [HRSample] = []
    private var timer: Timer?
    private var preSetHR: Int?
    private var restStartedAt: Date?
    /// When rest began and the earliest the heart-rate cue may say "ready".
    private var restBegan: Date?
    private var restHRCueAfter: Double = 45
    private weak var monitor: HeartRateMonitor?
    private weak var store: Store?
    private var activity: Activity<LiftActivityAttributes>?

    init(type: SessionType, mode: SessionMode, light: Bool, profile: Profile, sessions: [WorkoutSession]) {
        id = UUID()
        start = Date()
        self.type = type
        self.mode = mode
        units = profile.units
        let planned = SessionFit.fit(Templates.build(type, profile: profile, light: light, mode: mode), limit: profile.sessionMinutes)
        var firstHeavy = true
        items = planned.compactMap { p in
            guard let ex = p.exercise else { return nil }
            let t = Progression.target(for: ex, sessions: sessions, profile: profile, mode: mode)
            var warm: [SetTarget] = []
            if firstHeavy && ex.kind == .compound && ex.usesWeight {
                warm = Progression.warmups(for: ex, working: t.weight, units: profile.units)
                firstHeavy = false
            }
            return WorkoutItem(planned: p, warmups: warm, target: t)
        }
        let routine = Warmup.routine(for: type, light: light)
        warmup = routine.isEmpty ? nil : routine
        prefill()
    }

    init(draft: WorkoutDraft) {
        id = draft.id
        start = draft.start
        type = draft.type
        mode = draft.mode
        units = Units.current
        items = draft.items
        index = min(draft.index, max(0, draft.items.count - 1))
        hr = draft.hr
        prefill()
    }

    func attach(monitor: HeartRateMonitor, store: Store) {
        self.monitor = monitor
        self.store = store
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        LiftActivityActions.handler = { [weak self] action in
            switch action {
            case "done": self?.doneSet()
            case "skipRest": self?.skipRest()
            default: break
            }
        }
        if !Demo.isActive {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        startActivity()
    }

    // MARK: State

    var current: WorkoutItem? { items.indices.contains(index) ? items[index] : nil }
    var isResting: Bool { restEnd.map { $0 > now } ?? false }
    var restRemaining: Int { max(0, Int((restEnd ?? now).timeIntervalSince(now).rounded(.up))) }
    var allDone: Bool { items.allSatisfy(\.isComplete) }
    var elapsed: TimeInterval { now.timeIntervalSince(start) }
    var bpm: Int? { monitor?.liveBPM }

    var setLabel: String {
        guard let c = current else { return "" }
        if c.inWarmup { return "Warm-up \(c.warmupsDone + 1) of \(c.warmups.count)" }
        return "Set \(min(c.workDone + 1, c.planned.sets)) of \(c.planned.sets)"
    }

    var unitLabel: String {
        switch current?.exercise.unit {
        case .contacts?: return "jumps"
        case .minutes?: return "min"
        default: return current?.exercise.id == "plank" ? "sec" : "reps"
        }
    }

    /// The other half of the current superset, if any.
    func partner(of i: Int) -> Int? {
        guard items.indices.contains(i), let g = items[i].planned.superset else { return nil }
        return items.indices.first { $0 != i && items[$0].planned.superset == g }
    }

    /// "Superset with Barbell row" under the exercise name.
    var supersetLabel: String? {
        guard let j = partner(of: index) else { return nil }
        return "Superset with \(items[j].exercise.name)"
    }

    /// What's next after this set, for the preview line.
    var nextPreview: String? {
        guard let c = current else { return nil }
        if let j = partner(of: index), !c.inWarmup, !items[j].isComplete {
            let item = items[j]
            let t = item.target
            return item.exercise.usesWeight ? "Next: \(item.exercise.name), \(t.weight.wtu) × \(t.reps)" : "Next: \(item.exercise.name)"
        }
        if c.inWarmup || c.workDone + 1 < c.planned.sets { return nil }
        guard let n = items.indices.first(where: { $0 > index && !items[$0].isComplete }) else { return nil }
        let item = items[n]
        let t = item.warmups.first ?? item.target
        return item.exercise.usesWeight ? "Next: \(item.exercise.name), \(t.weight.wtu) × \(t.reps)" : "Next: \(item.exercise.name)"
    }

    private func prefill() {
        guard let c = current else { return }
        if c.inWarmup {
            let w = c.warmups[c.warmupsDone]
            weight = w.weight; reps = w.reps
        } else if let last = c.done.last(where: { !$0.isWarmup }) {
            if let w = c.nextWeight {
                weight = w; reps = c.target.reps
            } else {
                weight = last.weight; reps = c.target.reps
                if last.weight != c.target.weight { reps = last.reps }
            }
        } else {
            weight = c.target.weight; reps = c.target.reps
        }
    }

    // MARK: Actions

    func doneSet() {
        guard var c = current, !c.isComplete else { return }
        let warm = c.inWarmup
        var set = LoggedSet(exerciseID: c.planned.exerciseID, weight: c.exercise.usesWeight ? weight : 0,
                            reps: reps, isWarmup: warm)
        set.endHR = bpm
        adjustNote = nil
        if !warm { c.nextWeight = nil }
        // Reps well over or under target: change the weight for the next set now, not next week.
        if !warm, c.workDone + 1 < c.planned.sets,
           let w = Progression.nextWeight(after: set, target: c.target, exercise: c.exercise, units: units) {
            adjustNote = (w > set.weight ? "That was easy: next set " : "Tough set: next set ") + w.wtu
            c.nextWeight = w
        }
        c.done.append(set)
        items[index] = c
        Haptics.tap()

        // Supersets: after the first half go straight to the partner; rest after the pair.
        let here = index
        var restNow = true
        if !warm, let j = partner(of: here), !items[j].isComplete, !items[j].inWarmup {
            restNow = items[j].workDone >= c.workDone
            index = j
            prefill()
        } else if c.isComplete {
            advance()
        } else {
            prefill()
        }
        if c.isComplete, c.exercise.unit == .reps, !c.effortAsked { effortPrompt = here }
        if !allDone {
            var rest = warm ? 45 : c.exercise.restSeconds
            if let j = partner(of: here), !warm { rest = max(rest, items[j].exercise.restSeconds) }
            if !restNow { rest = 0; cancelRestNotification(); restEnd = nil }
            if rest > 0 { startRest(seconds: rest, hrCueAfter: warm ? 30 : Rest.earliestHRCue(planned: rest, kind: c.exercise.kind)) }
        } else {
            restEnd = nil
            cancelRestNotification()
        }
        saveDraft()
        updateActivity()
    }

    func setEffort(_ rir: Int, for itemIndex: Int) {
        guard items.indices.contains(itemIndex) else { return }
        for i in items[itemIndex].done.indices where !items[itemIndex].done[i].isWarmup {
            items[itemIndex].done[i].rir = rir
        }
        items[itemIndex].effortAsked = true
        effortPrompt = nil
        saveDraft()
    }

    func skipEffort() {
        if let i = effortPrompt, items.indices.contains(i) { items[i].effortAsked = true }
        effortPrompt = nil
    }

    func finishWarmup() {
        warmup = nil
        Haptics.tap()
    }

    func skipRest() {
        restEnd = nil
        cancelRestNotification()
        updateActivity()
    }

    func select(_ i: Int) {
        guard items.indices.contains(i) else { return }
        index = i
        prefill()
        updateActivity()
    }

    func addSet() {
        guard items.indices.contains(index) else { return }
        items[index].planned.sets += 1
        prefill()
        saveDraft()
    }

    func addSetTo(_ i: Int) {
        guard items.indices.contains(i) else { return }
        items[i].planned.sets += 1
        select(i)
        saveDraft()
    }

    func skipExercise() {
        guard items.indices.contains(index) else { return }
        items[index].planned.sets = items[index].workDone
        items[index].warmups = Array(items[index].warmups.prefix(items[index].warmupsDone))
        advance()
        saveDraft()
        updateActivity()
    }

    /// What the current exercise can be swapped for: its alternatives that aren't already in this session.
    var swapOptions: [String] {
        guard let c = current else { return [] }
        let inSession = Set(items.map(\.planned.exerciseID))
        return c.planned.alternatives.filter { !inSession.contains($0) }
    }

    func swap(to exerciseID: String, profile: Profile, sessions: [WorkoutSession]) {
        guard items.indices.contains(index), let ex = ExerciseLibrary.get(exerciseID),
              !items.contains(where: { $0.planned.exerciseID == exerciseID }) else { return }
        var item = items[index]
        let old = item.planned.exerciseID
        item.planned.alternatives = item.planned.alternatives.filter { $0 != exerciseID } + [old]
        item.planned.exerciseID = exerciseID
        item.target = Progression.target(for: ex, sessions: sessions, profile: profile, mode: mode)
        item.warmups = item.done.isEmpty && !item.warmups.isEmpty ? Progression.warmups(for: ex, working: item.target.weight, units: profile.units) : []
        item.done = []
        item.nextWeight = nil
        items[index] = item
        prefill()
        saveDraft()
        updateActivity()
    }

    private func advance() {
        if let n = items.indices.first(where: { $0 > index && !items[$0].isComplete })
            ?? items.indices.first(where: { !items[$0].isComplete }) {
            index = n
        }
        prefill()
    }

    // MARK: Rest and heart rate

    private func startRest(seconds: Int, hrCueAfter: Double) {
        restStartedAt = Date()
        restBegan = restStartedAt
        restHRCueAfter = hrCueAfter
        restEnd = Date().addingTimeInterval(TimeInterval(seconds))
        restReadyByHR = false
        preSetHR = preSetHR ?? bpm
        scheduleRestNotification(at: restEnd!)
    }

    private func tick() {
        now = Date()
        if let b = bpm { hr.append(HRSample(t: now.timeIntervalSince(start), bpm: b)) }

        if let started = restStartedAt, now.timeIntervalSince(started) >= 60, let b = bpm {
            // Record heart rate one minute into rest on the last logged set.
            for i in items.indices.reversed() {
                if let j = items[i].done.indices.last, items[i].done[j].recoveryHR == nil,
                   items[i].done[j].completedAt >= started.addingTimeInterval(-2) {
                    items[i].done[j].recoveryHR = b
                    break
                }
            }
            restStartedAt = nil
        }

        if let end = restEnd {
            if end <= now {
                restEnd = nil
                Haptics.success()
                updateActivity()
            } else if !restReadyByHR, let base = preSetHR, let b = bpm, b <= base + 8,
                      let began = restBegan, now.timeIntervalSince(began) >= restHRCueAfter {
                restReadyByHR = true
            }
        }
        if !isResting { preSetHR = bpm }
        let secs = Int(now.timeIntervalSince(start))
        if secs % 30 == 0 { saveDraft() }
        if secs % 10 == 0 && bpm != nil { updateActivity() }
    }

    // MARK: Finish

    func finish(rpe: Double?) -> WorkoutSession {
        timer?.invalidate()
        cancelRestNotification()
        endActivity()
        LiftActivityActions.handler = nil
        store?.clearDraft()
        return WorkoutSession(id: id, start: start, end: Date(), sessionType: type,
                              sets: items.flatMap(\.done).sorted { $0.completedAt < $1.completedAt },
                              hr: hr, rpe: rpe)
    }

    func discard() {
        timer?.invalidate()
        cancelRestNotification()
        endActivity()
        LiftActivityActions.handler = nil
        store?.clearDraft()
    }

    private func saveDraft() {
        store?.saveDraft(WorkoutDraft(id: id, start: start, type: type, mode: mode, items: items, index: index, hr: hr))
    }

    // MARK: Notifications

    private func scheduleRestNotification(at date: Date) {
        cancelRestNotification()
        let content = UNMutableNotificationContent()
        content.title = "Rest's up"
        content.body = current.map { "\($0.exercise.name): \(setLabel.lowercased())" } ?? "Next set"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "lift.rest", content: content, trigger: trigger))
    }

    private func cancelRestNotification() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["lift.rest"])
    }

    // MARK: Live Activity

    private var activityState: LiftActivityAttributes.ContentState {
        let c = current
        let target: String
        if let c, c.exercise.usesWeight { target = "\(weight.wtu) × \(reps)" } else { target = "\(reps) \(unitLabel)" }
        return LiftActivityAttributes.ContentState(
            exercise: c?.exercise.name ?? "Done", setLabel: allDone ? "All sets done" : setLabel, target: target,
            isResting: isResting, restEnd: restEnd ?? Date(), bpm: bpm ?? 0, finished: allDone)
    }

    private func startActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled, activity == nil else { return }
        let attrs = LiftActivityAttributes(sessionName: type.name, start: start)
        activity = try? Activity.request(attributes: attrs, content: .init(state: activityState, staleDate: nil))
    }

    private func updateActivity() {
        guard let activity else { return }
        let state = activityState
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    private func endActivity() {
        guard let activity else { return }
        let state = activityState
        Task { await activity.end(.init(state: state, staleDate: nil), dismissalPolicy: .immediate) }
        self.activity = nil
    }
}
