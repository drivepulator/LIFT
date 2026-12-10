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
    @StateObject private var nav = AppNav()
    @State private var live: LiveWorkout?
    @State private var finished: WorkoutSession?
    /// The session that was just logged, so its summary can celebrate.
    @State private var justSaved: UUID?

    var body: some View {
        Group {
            if store.isSetUp {
                // Both screens stay alive, so switching never loses your place (same as FIGHT).
                ZStack {
                    TodayView(start: start)
                        .opacity(nav.tab == .today ? 1 : 0)
                        .allowsHitTesting(nav.tab == .today)
                        .accessibilityHidden(nav.tab != .today)
                    ProgressTab()
                        .opacity(nav.tab == .progress ? 1 : 0)
                        .allowsHitTesting(nav.tab == .progress)
                        .accessibilityHidden(nav.tab != .progress)
                }
                .contentMargins(.bottom, LiftTabBar.height + 16, for: .scrollContent)
                .contentMargins(.bottom, LiftTabBar.height, for: .scrollIndicators)
                .overlay(alignment: .bottom) { LiftTabBar() }
                .sheet(isPresented: $nav.showingYou) { YouView() }
                .sheet(isPresented: $nav.showingStart) { StartSheet(start: start) }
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
            ReviewView(session: s, fresh: s.id == justSaved)
        }
        .task {
            if Demo.isActive { runDemo(); return }
            TodaySnapshot.installReload()
            store.rescheduleReminders()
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
        .environmentObject(nav)
    }

    /// Screenshot mode: open the requested screen with a strap "connected".
    private func runDemo() {
        guard store.isSetUp else { return }
        monitor.simulate(bpm: 128, name: "Polar H10")
        switch Demo.screen {
        case "progress", "lift", "part": nav.tab = .progress
        case "sessions": nav.tab = .progress; nav.progressSegment = .sessions
        case "you", "method": nav.showingYou = true
        case "start": nav.showingStart = true
        case "logger":
            guard let p = store.profile else { return }
            let a = store.advice
            let w = LiveWorkout(type: a.session == .zone2 || a.session == nil ? .upperA : a.session!, mode: a.mode,
                                light: a.light, profile: p, sessions: store.sessions)
            w.attach(monitor: monitor, store: store)
            Demo.prepare(w)
            live = w
        case "review": finished = store.sessions.last
        default: nav.tab = .today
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
        justSaved = s.id
        finished = s
        Feedback.play(.workoutSaved)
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
        guard health.isAuthorized else { store.publishWidget(); return }
        await health.requestNewTypesIfNeeded()
        store.setHealthFights(await health.fightSessions())
        store.addWeighIns(await health.bodyWeights())
        store.publishWidget()
    }
}

extension LiveWorkout: Identifiable {}
