import Foundation
import HealthKit

/// Apple Health is the bridge between the family apps: LIFT saves strength workouts,
/// and reads kickboxing sessions (from FIGHT or any watch) to count them as training load.
@MainActor
final class HealthKitManager: ObservableObject {
    @Published private(set) var isAuthorized = false
    @Published var statusMessage: String?

    private let store = HKHealthStore()
    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private let heartRate = HKQuantityType(.heartRate)
    private let bodyMass = HKQuantityType(.bodyMass)
    private let hrv = HKQuantityType(.heartRateVariabilitySDNN)
    private let restingHR = HKQuantityType(.restingHeartRate)
    private let sleep = HKCategoryType(.sleepAnalysis)
    private let bpmUnit = HKUnit.count().unitDivided(by: .minute())

    static let fightTypes: [HKWorkoutActivityType] = [.kickboxing, .boxing, .martialArts, .wrestling]

    init() {
        if isAvailable {
            isAuthorized = store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
        }
    }

    func requestAuthorization() async {
        guard isAvailable else { statusMessage = "Apple Health isn't available on this device."; return }
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), heartRate, restingHR]
        let read: Set<HKObjectType> = [HKObjectType.workoutType(), heartRate, bodyMass, hrv, restingHR, sleep]
        do {
            try await store.requestAuthorization(toShare: share, read: read)
            isAuthorized = store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    /// Asks once more if an update added types the user hasn't been asked about (resting HR, HRV writes).
    func requestNewTypesIfNeeded() async {
        guard isAvailable, isAuthorized, store.authorizationStatus(for: restingHR) == .notDetermined else { return }
        await requestAuthorization()
    }

    // MARK: Reading

    /// Kickboxing / boxing / martial-arts workouts in the last `days` days.
    func fightSessions(days: Int = 84) async -> [FightLoad] {
        guard isAvailable else { return [] }
        let start = Date().addingTimeInterval(-Double(days) * 86_400)
        let types = Self.fightTypes.map { HKQuery.predicateForWorkouts(with: $0) }
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: start, end: nil),
            NSCompoundPredicate(orPredicateWithSubpredicates: types)
        ])
        let workouts: [HKWorkout] = await samples(HKObjectType.workoutType(), predicate: predicate, limit: HKObjectQueryNoLimit)
        return workouts.map { w in
            let avg = w.statistics(for: heartRate)?.averageQuantity()?.doubleValue(for: bpmUnit)
            let drill = w.metadata?["FightDrill"] as? String ?? ""
            let logged = (w.metadata?["FightRPE"] as? NSNumber)?.doubleValue ?? 0
            let sparring = drill.localizedCaseInsensitiveContains("sparring") || drill.localizedCaseInsensitiveContains("shark")
            return FightLoad(date: w.startDate, minutes: w.duration / 60, averageHR: avg.map { Int($0) },
                             rpe: logged > 0 ? logged : (sparring ? 8 : 7), fromHealth: true, isSparring: sparring)
        }
    }

    /// Body-weight readings from the last `days` days (smart scales, the Health app, FIGHT if it writes them).
    func bodyWeights(days: Int = 90) async -> [WeighIn] {
        guard isAvailable, isAuthorized else { return [] }
        let p = HKQuery.predicateForSamples(withStart: Date().addingTimeInterval(-Double(days) * 86_400), end: nil)
        let s: [HKQuantitySample] = await samples(bodyMass, predicate: p, limit: 200)
        return s.map { WeighIn(date: $0.startDate, kg: $0.quantity.doubleValue(for: .gramUnit(with: .kilo)), source: .health) }
    }

    func latestBodyWeight() async -> Double? {
        let s: [HKQuantitySample] = await samples(bodyMass, predicate: nil, limit: 1)
        return s.first?.quantity.doubleValue(for: .gramUnit(with: .kilo))
    }

    /// This morning's HRV (SDNN, from Apple Watch) and resting heart rate.
    func morningVitals() async -> (hrv: Double?, restingHR: Int?) {
        let since = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-6 * 3600)
        let p = HKQuery.predicateForSamples(withStart: since, end: nil)
        let h: [HKQuantitySample] = await samples(hrv, predicate: p, limit: 1)
        let r: [HKQuantitySample] = await samples(restingHR, predicate: p, limit: 1)
        return (h.first?.quantity.doubleValue(for: .secondUnit(with: .milli)),
                r.first.map { Int($0.quantity.doubleValue(for: bpmUnit)) })
    }

    /// Hours asleep last night.
    func lastNightSleep() async -> Double? {
        let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-12 * 3600)
        let p = HKQuery.predicateForSamples(withStart: start, end: Date())
        let s: [HKCategorySample] = await samples(sleep, predicate: p, limit: HKObjectQueryNoLimit)
        let asleep = s.filter { HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue).contains($0.value) }
        let secs = asleep.reduce(0) { $0 + $1.endDate.timeIntervalSince($1.startDate) }
        return secs > 0 ? secs / 3600 : nil
    }

    private func samples<T: HKSample>(_ type: HKSampleType, predicate: NSPredicate?, limit: Int) async -> [T] {
        await withCheckedContinuation { cont in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
            let q = HKSampleQuery(sampleType: type, predicate: predicate, limit: limit, sortDescriptors: [sort]) { _, results, _ in
                cont.resume(returning: (results as? [T]) ?? [])
            }
            store.execute(q)
        }
    }

    // MARK: Writing

    /// Saves a strap-measured morning resting HR so FIGHT and Apple Health see it too.
    /// HRV isn't written: Apple Health's HRV is SDNN and the strap reading is RMSSD, a different measure.
    func saveMorning(restingHR bpm: Int?, at date: Date) async {
        guard isAvailable, isAuthorized, let bpm, store.authorizationStatus(for: restingHR) == .sharingAuthorized else { return }
        let samples: [HKSample] = [HKQuantitySample(type: restingHR, quantity: HKQuantity(unit: bpmUnit, doubleValue: Double(bpm)),
                                                    start: date, end: date, metadata: ["LiftSource": "strap-morning-check"])]
        guard !samples.isEmpty else { return }
        do { try await store.save(samples) } catch { statusMessage = "Couldn't save your morning check to Apple Health." }
    }

    func save(_ session: WorkoutSession) async -> Bool {
        guard isAvailable, isAuthorized else { return false }
        let config = HKWorkoutConfiguration()
        config.activityType = session.sessionType == .zone2 ? .cycling : .traditionalStrengthTraining
        config.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: nil)
        let start = session.start
        let end = max(session.end, start.addingTimeInterval(60))
        do {
            try await builder.beginCollection(at: start)
            let hr: [HKSample] = session.hr.filter { $0.bpm > 0 }.map {
                let t = start.addingTimeInterval($0.t)
                return HKQuantitySample(type: heartRate, quantity: HKQuantity(unit: bpmUnit, doubleValue: Double($0.bpm)), start: t, end: t)
            }
            if !hr.isEmpty {
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                    builder.add(hr) { ok, err in
                        if let err { cont.resume(throwing: err) } else if !ok {
                            cont.resume(throwing: NSError(domain: "LIFT", code: 1))
                        } else { cont.resume() }
                    }
                }
            }
            var meta: [String: Any] = [HKMetadataKeyExternalUUID: session.id.uuidString,
                                       HKMetadataKeyIndoorWorkout: true,
                                       "LiftSession": session.sessionType.rawValue]
            if let rpe = session.rpe { meta["LiftRPE"] = rpe }
            try await builder.addMetadata(meta)
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
            return true
        } catch {
            statusMessage = "Couldn't save to Apple Health: \(error.localizedDescription)"
            return false
        }
    }
}
