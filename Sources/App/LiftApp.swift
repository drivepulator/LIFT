import SwiftUI

@main
struct LiftApp: App {
    @StateObject private var store: Store

    init() {
        if Demo.isActive {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let s = Store(directory: dir)
            s.familyLinkEnabled = false
            Demo.seed(s)
            _store = StateObject(wrappedValue: s)
        } else {
            _store = StateObject(wrappedValue: Store())
        }
    }
    @StateObject private var monitor = HeartRateMonitor()
    @StateObject private var health = HealthKitManager()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(monitor)
                .environmentObject(health)
                .tint(Theme.accent)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var monitor: HeartRateMonitor
    @EnvironmentObject private var health: HealthKitManager
    @Environment(\.scenePhase) private var phase
    @State private var tab = 0
    @State private var live: LiveWorkout?
    @State private var finished: WorkoutSession?

    var body: some View {
        Group {
            if store.isSetUp {
                TabView(selection: $tab) {
                    TodayView(start: start).tabItem { Label("Today", systemImage: "bolt.fill") }.tag(0)
                    ProgressTab().tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }.tag(1)
                    YouView().tabItem { Label("You", systemImage: "person.fill") }.tag(2)
                }
            } else {
                OnboardingView()
            }
        }
        .fullScreenCover(item: $live) { w in
            LoggerView(workout: w) { session in
                live = nil
                if let session { finishSession(session) }
            }
        }
        .sheet(item: $finished) { s in
            ReviewView(session: s)
        }
        .task {
            if Demo.isActive { runDemo(); return }
            monitor.resumeIfPaired()
            if let d = store.loadDraft(), live == nil {
                let w = LiveWorkout(draft: d)
                w.attach(monitor: monitor, store: store)
                live = w
            }
            await refreshHealth()
        }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await refreshHealth() } }
        }
        .background(Theme.canvas.ignoresSafeArea())
    }

    /// Screenshot mode: open the requested screen with a strap "connected".
    private func runDemo() {
        guard store.isSetUp else { return }
        monitor.simulate(bpm: 128, name: "Polar H10")
        switch Demo.screen {
        case "progress", "lift", "part": tab = 1
        case "you", "method": tab = 2
        case "logger":
            guard let p = store.profile else { return }
            let a = store.advice
            let w = LiveWorkout(type: a.session == .zone2 || a.session == nil ? .upperA : a.session!, mode: a.mode,
                                light: a.light, profile: p, sessions: store.sessions)
            w.attach(monitor: monitor, store: store)
            Demo.prepare(w)
            live = w
        case "review": finished = store.sessions.last
        default: tab = 0
        }
    }

    private func start(_ type: SessionType, _ mode: SessionMode, _ light: Bool) {
        guard let profile = store.profile else { return }
        let w = LiveWorkout(type: type, mode: mode, light: light, profile: profile, sessions: store.sessions)
        w.attach(monitor: monitor, store: store)
        live = w
    }

    private func finishSession(_ s: WorkoutSession) {
        guard !s.sets.isEmpty else { return }
        store.add(s)
        finished = s
        Haptics.success()
        Task {
            if await health.save(s) {
                var saved = s
                saved.savedToHealth = true
                store.update(saved)
            }
        }
    }

    private func refreshHealth() async {
        store.syncFamily()
        guard health.isAuthorized else { return }
        await health.requestNewTypesIfNeeded()
        store.setHealthFights(await health.fightSessions())
    }
}

extension LiveWorkout: Identifiable {}
