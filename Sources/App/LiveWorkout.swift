import Foundation
import ActivityKit
import UserNotifications
import SwiftUI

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

/// A live session. It runs in three stages: the general warm-up, a short countdown, then lifting.
/// Sets can only be logged while lifting, from the app or the Lock Screen.
@MainActor
final class LiveWorkout: ObservableObject {
    let id: UUID
    /// When lifting began (the workout clock). Before that, when the workout was opened.
    private(set) var start: Date
    let type: SessionType
    let mode: SessionMode

    @Published var items: [WorkoutItem]
    @Published var index: Int = 0
    @Published private(set) var stage: WorkoutStage
    /// The values the Done button will log. Pre-filled; the user nudges them only if needed.
    @Published var weight: Double = 0
    @Published var reps: Int = 0
    @Published private(set) var restEnd: Date?
    @Published private(set) var restReadyByHR = false
    /// Set after the last set of an exercise: ask Easy / Good / Max once.
    @Published var effortPrompt: Int?
    @Published private(set) var now = Date()
    /// The general warm-up steps (shown while `stage == .warmup`).
    let warmupSteps: [String]
    /// Why the weight just changed between sets, e.g. "Easy: up 2.5 kg".
    @Published private(set) var adjustNote: String?
    private(set) var countdownEnd: Date?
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
    private var lastCountdownTick: Int?

    static let countdownSeconds = 3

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
        warmupSteps = Warmup.routine(for: type, light: light)
        stage = warmupSteps.isEmpty ? .countdown : .warmup
        if stage == .countdown { countdownEnd = Date().addingTimeInterval(TimeInterval(Self.countdownSeconds)) }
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
        warmupSteps = []
        stage = .lifting
        prefill()
    }

    func attach(monitor: HeartRateMonitor, store: Store) {
        self.monitor = monitor
        self.store = store
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        LiftActivityActions.handler = { [weak self] action in
            switch action {
            case "done": self?.doneSet()
            case "warm": self?.finishWarmup(skipAll: false)
            case "skipRest": self?.skipRest()
            default: break
            }
        }
        if !Demo.isActive {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        // A strap paired before (or a watch already connected to the phone) is picked up by itself.
        if !monitor.isConnected { monitor.autoConnect() }
        startActivity()
    }

    // MARK: State

    var current: WorkoutItem? { items.indices.contains(index) ? items[index] : nil }
    var isResting: Bool { restEnd.map { $0 > now } ?? false }
    var restRemaining: Int { max(0, Int((restEnd ?? now).timeIntervalSince(now).rounded(.up))) }
    var allDone: Bool { items.allSatisfy(\.isComplete) }
    /// The workout clock: zero until the first set can be logged.
    var elapsed: TimeInterval { stage == .lifting ? now.timeIntervalSince(start) : 0 }
    var bpm: Int? { monitor?.liveBPM }
    var countdownLeft: Int? {
        guard stage == .countdown, let end = countdownEnd else { return nil }
        return max(1, Int(end.timeIntervalSince(now).rounded(.up)))
    }

    /// Working sets done and planned across the whole session.
    var workProgress: (done: Int, total: Int) {
        (items.map { min($0.workDone, $0.planned.sets) }.reduce(0, +), items.map(\.planned.sets).reduce(0, +))
    }

    var setLabel: String {
        guard let c = current else { return "" }
        if c.inWarmup { return "Warm-up set \(c.warmupsDone + 1) of \(c.warmups.count)" }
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
        if c.inWarmup {
            return c.warmupsDone + 1 < c.warmups.count ? nil
                : (c.exercise.usesWeight ? "Next: working sets, \((c.nextWeight ?? c.target.weight).wtu) × \(c.target.reps)" : "Next: working sets")
        }
        if c.workDone + 1 < c.planned.sets { return nil }
        guard let n = items.indices.first(where: { $0 > index && !items[$0].isComplete }) else { return nil }
        let item = items[n]
        let t = item.warmups.first ?? item.target
        return item.exercise.usesWeight ? "Next: \(item.exercise.name), \(t.weight.wtu) × \(t.reps)" : "Next: \(item.exercise.name)"
    }

    /// What can stand in for the current exercise: its alternatives that aren't already in this session.
    var swapOptions: [String] {
        guard let c = current else { return [] }
        let inSession = Set(items.map(\.planned.exerciseID))
        return c.planned.alternatives.filter { !inSession.contains($0) }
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
            weight = c.nextWeight ?? c.target.weight; reps = c.target.reps
        }
    }

    // MARK: Stages

    /// Done with the general warm-up. `skipAll` (the Skip button) also drops the warm-up sets,
    /// so the first set is a working set. "I'm warm" keeps them: they ramp up to the first heavy lift.
    func finishWarmup(skipAll: Bool) {
        guard stage == .warmup else { return }
        if skipAll { WorkoutRules.skipWarmupSets(&items) }
        stage = .countdown
        countdownEnd = Date().addingTimeInterval(TimeInterval(Self.countdownSeconds))
        lastCountdownTick = nil
        prefill()
        Feedback.play(.selection)
        saveDraft()
        updateActivity()
    }

    /// The countdown ran out or "Start now": the clock starts and sets can be logged.
    func beginLifting() {
        guard stage != .lifting else { return }
        stage = .lifting
        countdownEnd = nil
        start = Date()
        now = start
        hr = []
        Feedback.play(.go)
        saveDraft()
        updateActivity()
    }

    /// Drops the current exercise's remaining warm-up sets.
    func skipWarmupSets() {
        guard items.indices.contains(index), items[index].inWarmup else { return }
        WorkoutRules.skipWarmupSets(&items[index])
        prefill()
        Feedback.play(.selection)
        saveDraft()
        updateActivity()
    }

    // MARK: Actions

    func doneSet() {
        guard stage.canLog, var c = current, !c.isComplete else { return }
        let warm = c.inWarmup
        var set = LoggedSet(exerciseID: c.planned.exerciseID, weight: c.exercise.usesWeight ? weight : 0,
                            reps: reps, isWarmup: warm)
        set.endHR = bpm
        adjustNote = nil
        if !warm { c.nextWeight = nil }
        // Reps well over or under target: change the weight for the next set now, not next week.
        var adjusted = false
        if !warm, c.workDone + 1 < c.planned.sets,
           let w = Progression.nextWeight(after: set, target: c.target, exercise: c.exercise, units: units) {
            adjustNote = (w > set.weight ? "That was easy: next set " : "Tough set: next set ") + w.wtu
            c.nextWeight = w
            adjusted = true
        }
        c.done.append(set)
        items[index] = c
        Feedback.play(warm ? .warmupSetDone : (c.isComplete ? .exerciseDone : .setDone))
        if adjusted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { Feedback.play(.weightAdjusted) }
        }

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
        Feedback.play(.selection)
        saveDraft()
    }

    func skipEffort() {
        if let i = effortPrompt, items.indices.contains(i) { items[i].effortAsked = true }
        effortPrompt = nil
    }

    func skipRest() {
        restEnd = nil
        cancelRestNotification()
        Feedback.play(.selection)
        updateActivity()
    }

    func select(_ i: Int) {
        guard items.indices.contains(i) else { return }
        index = i
        prefill()
        Feedback.play(.selection)
        updateActivity()
    }

    func addSet() {
        addSetTo(index)
    }

    func addSetTo(_ i: Int) {
        guard items.indices.contains(i) else { return }
        items[i].planned.sets += 1
        if i == index { prefill() }
        Feedback.play(.selection)
        saveDraft()
        updateActivity()
    }

    func skipExercise() {
        guard items.indices.contains(index) else { return }
        items[index].planned.sets = items[index].workDone
        items[index].warmups = Array(items[index].warmups.prefix(items[index].warmupsDone))
        advance()
        Feedback.play(.selection)
        saveDraft()
        updateActivity()
    }

    /// Fixes a set logged with the wrong numbers.
    func editSet(item i: Int, setID: UUID, weight: Double, reps: Int) {
        guard items.indices.contains(i) else { return }
        WorkoutRules.edit(&items[i], setID: setID, weight: weight, reps: reps)
        Feedback.play(.saved)
        saveDraft()
    }

    /// Removes a logged set (logged by mistake). It's planned again.
    func deleteSet(item i: Int, setID: UUID) {
        guard items.indices.contains(i) else { return }
        WorkoutRules.delete(&items[i], setID: setID)
        if i == index { prefill() }
        Feedback.play(.deleted)
        saveDraft()
        updateActivity()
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
        Feedback.play(.selection)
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

    private var lastSecond = -1

    private func tick() {
        now = Date()

        if stage == .countdown, let end = countdownEnd {
            let left = Int(end.timeIntervalSince(now).rounded(.up))
            if left <= 0 {
                // Screenshot of the countdown: hold it.
                if Demo.isActive && Demo.anchor == "ready" { return }
                beginLifting()
            } else if left != lastCountdownTick {
                lastCountdownTick = left
                Feedback.play(.countdownTick)
                updateActivity()
            }
            return
        }
        guard stage == .lifting else { return }

        // Once a second from here on.
        let secs = Int(now.timeIntervalSince(start))
        guard secs != lastSecond else { return }
        lastSecond = secs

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
                Feedback.play(.restOver)
                updateActivity()
            } else if !restReadyByHR, let base = preSetHR, let b = bpm, b <= base + 8,
                      let began = restBegan, now.timeIntervalSince(began) >= restHRCueAfter {
                restReadyByHR = true
                Feedback.play(.hrRecovered)
            }
        }
        if !isResting { preSetHR = bpm }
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
        Feedback.play(.deleted)
    }

    /// Only a session that has reached the lifting stage is worth recovering after a crash.
    private func saveDraft() {
        guard stage == .lifting else { return }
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
        switch stage {
        case .warmup:
            return .init(exercise: "Warm-up", setLabel: "About 5 min", target: "First up: \(c?.exercise.name ?? type.name)",
                         isResting: false, restEnd: Date(), bpm: bpm ?? 0, stage: stage.rawValue)
        case .countdown:
            return .init(exercise: c?.exercise.name ?? type.name, setLabel: "Get ready", target: target,
                         isResting: false, restEnd: Date(), bpm: bpm ?? 0, stage: stage.rawValue, countdownEnd: countdownEnd)
        case .lifting:
            return .init(exercise: c?.exercise.name ?? "Done", setLabel: allDone ? "All sets done" : setLabel, target: target,
                         isResting: isResting, restEnd: restEnd ?? Date(), bpm: bpm ?? 0, finished: allDone,
                         stage: stage.rawValue, clockStart: start, isWarmupSet: c?.inWarmup ?? false)
        }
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
