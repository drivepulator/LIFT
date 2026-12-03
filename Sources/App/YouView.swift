import SwiftUI

struct YouView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var monitor: HeartRateMonitor
    @State private var editing = false
    @State private var showStrap = false
    @State private var viewing: WorkoutSession?
    @State private var confirmReset = false
    @State private var path: [String] = Demo.at("method") ? ["method"] : []

    /// Which bridge to FIGHT is live: the shared App Group file, or Apple Health only.
    private var fightLinkStatus: String {
        guard store.familyLinkActive else { return "Via Apple Health" }
        guard let f = store.family else { return "Waiting for FIGHT" }
        return "Linked · " + f.updated.formatted(.relative(presentation: .named))
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let p = store.profile {
                    Section {
                        Button { editing = true } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(p.name.isEmpty ? "Your profile" : p.name).font(.headline)
                                Text("\(p.bodyWeight.wtr) · \(p.age) y · \(p.experience.name.lowercased()) · \(p.gymDays) gym days · \(p.setup.name.lowercased())")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                Text(p.fightSessions.isEmpty ? "No kickboxing set"
                                     : "Kickboxing: " + p.fightSessions.map { "\(Weekday.short($0.weekday)) \($0.intensity.name.lowercased())" }.joined(separator: ", "))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(.primary)
                        Button("Change schedule, gym or goals") { editing = true }
                    }

                    Section("Body weight") {
                        BigStepper(value: Binding(get: { p.units.show(p.bodyWeight) }, set: { v in
                            var q = p; q.bodyWeight = p.units.toKg(v); store.saveProfile(q)
                        }), step: p.units == .kg ? 0.5 : 1, range: p.units == .kg ? 35...250 : 77...550, unit: p.units.label)
                        if health.isAuthorized {
                            Button("Use latest from Apple Health") {
                                Task {
                                    if let w = await health.latestBodyWeight() {
                                        var q = p; q.bodyWeight = (w * 2).rounded() / 2; store.saveProfile(q)
                                    }
                                }
                            }
                        }
                    }

                    Section {
                        Picker("Units", selection: Binding(get: { p.units }, set: { u in
                            var q = p; q.units = u; store.saveProfile(q)
                        })) {
                            ForEach(WeightUnit.allCases) { Text($0.name).tag($0) }
                        }
                        Toggle(isOn: Binding(get: { p.includeSquat }, set: { v in
                            var q = p; q.includeSquat = v; store.saveProfile(q)
                        })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Light front squats")
                                Text("2 easy sets on leg days so quads get a level. Off by default: kickboxing covers your legs.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } header: { Text("Training").id("training") }

                    Section("Fight") {
                        if let d = p.fightDate {
                            LabeledContent("Fight date", value: d.formatted(date: .abbreviated, time: .omitted))
                            Button("Clear fight date", role: .destructive) {
                                var q = p; q.fightDate = nil; store.saveProfile(q)
                            }
                        } else {
                            Text("Add a fight date in profile setup to taper the gym before it.").font(.subheadline).foregroundStyle(.secondary)
                        }
                        if let until = p.deloadUntil, until > Date() {
                            LabeledContent("Deload until", value: until.formatted(date: .abbreviated, time: .omitted))
                            Button("End deload now") { var q = p; q.deloadUntil = Date(); store.saveProfile(q) }
                        }
                    }
                }

                Section {
                    Button { showStrap = true } label: {
                        LabeledContent("Heart-rate strap", value: monitor.isConnected ? (monitor.deviceName ?? "Connected") : "Not connected")
                    }
                    .foregroundStyle(.primary)
                    if health.isAvailable {
                        if health.isAuthorized {
                            LabeledContent("Apple Health", value: "Connected")
                        } else {
                            Button("Connect Apple Health") { Task { await health.requestAuthorization() } }
                        }
                    }
                    LabeledContent("FIGHT", value: fightLinkStatus)
                    if let m = health.statusMessage { Text(m).font(.caption).foregroundStyle(.secondary) }
                } header: { Text("Connections").id("connections") }

                Section {
                    if store.sessions.isEmpty {
                        Text("No workouts yet.").foregroundStyle(.secondary)
                    }
                    ForEach(store.sessions.reversed()) { s in
                        Button { viewing = s } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.sessionType.name).font(.headline)
                                    Text(s.start.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(s.workSets.count) sets · \(Int(s.minutes)) min").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                    .onDelete { idx in
                        let list = Array(store.sessions.reversed())
                        for i in idx { store.delete(list[i]) }
                    }
                } header: {
                    Text("History").id("history")
                }

                Section {
                    NavigationLink("How LIFT works", value: "method")
                    Button("Reset all data", role: .destructive) { confirmReset = true }
                } footer: {
                    Text("Everything stays on this iPhone. No account, no server. Part of the FIGHT family.")
                }
            }
            .demoScroll()
            .navigationTitle("You")
            .navigationDestination(for: String.self) { _ in MethodView() }
            .fullScreenCover(isPresented: $editing) {
                OnboardingView(editing: store.profile) { editing = false }
            }
            .sheet(isPresented: $showStrap) { StrapView() }
            .sheet(item: $viewing) { ReviewView(session: $0) }
            .confirmationDialog("Delete every workout and your profile?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Delete everything", role: .destructive) { store.resetAll() }
            }
        }
    }
}

struct MethodView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                block("Strength levels",
                      "Each lift's estimated one-rep max (Epley formula, sets of 12 reps or fewer, counting reps left in the tank) is compared with body-weight standards, scaled because strength grows slower than body weight. Five levels: Beginner, Novice, Intermediate, Advanced, Elite. A body part's level is its best lift.")
                block("What to lift next",
                      "Double progression. Hit the top of the rep range on every set and the weight goes up next time. Miss the bottom twice and it comes down 10 %.")
                block("Fitting around kickboxing",
                      "Adding cardio barely dents muscle and strength, but it does blunt power, more so in the same session. So LIFT keeps 6+ hours between lifting and kickboxing, keeps heavy legs 48 h away from sparring, uses the bike for zone 2, and puts plyos at the start of leg day when you're fresh.")
                block("Volume",
                      "Muscle grows best with 10–20 hard sets per muscle per week, each muscle trained twice. Quads get less because kickboxing already works them.")
                block("Readiness",
                      "Training form (fitness minus fatigue from gym and kickboxing), heart-rate variability and resting heart rate against your normal, sleep, soreness and hours since your last hard session. Same model as FIGHT.")
                block("Load",
                      "Heart-rate TRIMP blended with session effort × minutes, for both gym and kickboxing, so one number covers your whole week.")
                Text("Not medical advice. Stop if something hurts.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .navigationTitle("How LIFT works")
    }

    private func block(_ title: String, _ text: String) -> some View {
        Card {
            Text(title).font(.headline)
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
