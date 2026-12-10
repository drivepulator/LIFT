import SwiftUI
import UniformTypeIdentifiers

struct YouView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var monitor: HeartRateMonitor
    @AppStorage(Feedback.soundsKey) private var sounds = true
    @State private var editing = false
    @State private var showStrap = false
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false
    @State private var path: [String] = Demo.at("method") ? ["method"] : []
    @State private var sharing: SharedFile?
    @State private var importing = false
    @State private var pendingRestore: Backup?
    @State private var problem: String?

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
                                     : "Kickboxing: " + p.fightSessions.sorted { Weekday.position($0.weekday) < Weekday.position($1.weekday) }.map { "\(Weekday.short($0.weekday)) \($0.intensity.name.lowercased())" }.joined(separator: ", "))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(.primary)
                        Button("Change schedule, gym or goals") { editing = true }
                    }

                    Section {
                        BigStepper(value: Binding(get: { p.units.show(p.bodyWeight) }, set: { v in
                            store.logWeight(p.units.toKg(v))
                        }), step: p.units == .kg ? 0.5 : 1, range: p.units == .kg ? 35...250 : 77...550, unit: p.units.label)
                        if let r = BodyWeight.weeklyRate(store.weighIns) {
                            LabeledContent("Trend", value: String(format: "%+.1f %% a week", r * 100))
                        }
                        if let last = store.weighIns.last {
                            LabeledContent("Last reading", value: last.date.formatted(.relative(presentation: .named)) + " · " + last.source.label)
                        }
                    } header: { Text("Body weight") } footer: {
                        Text("Updates itself from Apple Health and FIGHT. Strength levels use a 7-day average, so one heavy morning doesn't move them.")
                    }

                    Section {
                        Picker("Units", selection: Binding(get: { p.units }, set: { u in
                            var q = p; q.units = u; store.saveProfile(q)
                        })) {
                            ForEach(WeightUnit.allCases) { Text($0.name).tag($0) }
                        }
                        Picker("Session length", selection: Binding(get: { p.sessionMinutes ?? 0 }, set: { m in
                            var q = p; q.sessionMinutes = m == 0 ? nil : m; store.saveProfile(q)
                        })) {
                            Text("No limit").tag(0)
                            ForEach([40, 50, 60, 75], id: \.self) { Text("\($0) min").tag($0) }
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
                        Toggle(isOn: $sounds) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Sounds")
                                Text("Short tones when a set is logged, rest ends or a sensor connects. They play over your music and on silent. Haptics stay on.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .onChange(of: sounds) { _, on in if on { Feedback.play(.setDone) } }
                    } header: { Text("Training").id("training") }

                    Section("Fight") {
                        if let d = p.fightDate {
                            LabeledContent("Fight date", value: d.formatted(date: .abbreviated, time: .omitted))
                            Toggle("Making weight", isOn: Binding(get: { p.weighInTarget != nil }, set: { on in
                                var q = p; q.weighInTarget = on ? ((p.bodyWeight - 3) * 2).rounded() / 2 : nil; store.saveProfile(q)
                            }))
                            if let t = p.weighInTarget {
                                BigStepper(value: Binding(get: { p.units.show(t) }, set: { v in
                                    var q = p; q.weighInTarget = p.units.toKg(v); store.saveProfile(q)
                                }), step: p.units == .kg ? 0.5 : 1, range: p.units == .kg ? 35...250 : 77...550, unit: p.units.label + " at weigh-in")
                                if let c = store.cut { Text(c.advice).font(.caption).foregroundStyle(.secondary) }
                            }
                            Button("Clear fight date", role: .destructive) {
                                var q = p; q.fightDate = nil; q.weighInTarget = nil; store.saveProfile(q)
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

                if let p = store.profile {
                    Section {
                        Toggle("Training reminders", isOn: Binding(get: { p.remindersOn == true }, set: { on in
                            var q = p; q.remindersOn = on; store.saveProfile(q)
                        }))
                        if p.remindersOn == true {
                            ForEach(store.plan.filter { $0.gym != nil || $0.zone2 }.sorted { Weekday.position($0.weekday) < Weekday.position($1.weekday) }) { day in
                                DatePicker(Weekday.long(day.weekday) + " · " + (day.gym?.name ?? "Zone 2"),
                                           selection: reminderTime(day, p), displayedComponents: .hourAndMinute)
                            }
                        }
                    } header: { Text("Reminders") } footer: {
                        Text("A note on each training day saying what's planned. Set a time per day.")
                    }

                    Section {
                        Button {
                            if let r = store.coachReport(), let url = CoachReportPDF.file(r) { sharing = SharedFile(url: url) }
                        } label: { Label("Send report to coach", systemImage: "doc.richtext") }
                        Button {
                            do { sharing = SharedFile(url: try store.backupFile()) } catch { problem = error.localizedDescription }
                        } label: { Label("Back up everything", systemImage: "square.and.arrow.up") }
                        Button { importing = true } label: { Label("Restore from a backup", systemImage: "arrow.counterclockwise") }
                    } header: { Text("Coach and backup") } footer: {
                        Text("The report is a PDF of the last 4 weeks: sessions, strength, volume, recovery, weight and anything that needs a look. The backup is one file with all your data; keep it in Files or iCloud Drive.")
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
                    NavigationLink("How LIFT works", value: "method")
                    Button("Reset all data", role: .destructive) { confirmReset = true }
                } footer: {
                    Text("Everything stays on this iPhone. No account, no server. Part of the FIGHT family.")
                }
            }
            .demoScroll()
            .scrollContentBackground(.hidden)
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("You")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .navigationDestination(for: String.self) { _ in MethodView() }
            .fullScreenCover(isPresented: $editing) {
                OnboardingView(editing: store.profile) { editing = false }
            }
            .sheet(isPresented: $showStrap) { StrapView() }
            .sheet(item: $sharing) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do { pendingRestore = try Backup.decode(Data(contentsOf: url)) } catch { problem = error.localizedDescription }
            }
            .confirmationDialog("Replace everything on this iPhone with the backup?",
                                isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
                                titleVisibility: .visible) {
                Button("Restore backup", role: .destructive) {
                    if let b = pendingRestore { store.restore(b) }
                    pendingRestore = nil
                }
            } message: {
                if let b = pendingRestore {
                    Text("\(b.sessions.count) sessions from \(b.exported.formatted(date: .abbreviated, time: .omitted)).")
                }
            }
            .alert("Couldn't do that", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(problem ?? "") }
            .confirmationDialog("Delete every workout and your profile?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Delete everything", role: .destructive) { store.resetAll() }
            }
        }
    }
}

extension YouView {
    /// A day's reminder time as a Date for the picker; saved as minutes after midnight.
    func reminderTime(_ day: DayPlan, _ p: Profile) -> Binding<Date> {
        Binding(get: {
            let m = TrainingReminders.minutes(for: day, profile: p)
            return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            var q = p
            var times = q.reminderTimes ?? [:]
            times[day.weekday] = (c.hour ?? 17) * 60 + (c.minute ?? 30)
            q.reminderTimes = times
            store.saveProfile(q)
        })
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
                block("Between sets",
                      "If a set was much easier than planned (3+ reps over), the next set goes up a step. If it was 2+ reps short, it drops about 7 %. Adjusting to how you feel on the day beats a fixed plan.")
                block("Short on time",
                      "Set a session length and LIFT pairs lifts that work different muscles into supersets, so they share the rest; that saves close to half the time without costing reps. If it still doesn't fit, the last small exercises lose a set, then go. Big lifts and jumps are never cut.")
                block("Warm-up",
                      "Five minutes before the first lift: get warm, wake up the hips and shoulders, then build up. Warm-ups like this cut sports injuries by about a third.")
                block("Making weight",
                      "Set a weigh-in target with your fight date. LIFT keeps the weights heavy and doesn't chase extra reps; strength holds well in a deficit that way. Losing more than about 1 % of body weight a week costs muscle, so then it trims a set until it slows.")
                block("Fitting around kickboxing",
                      "Adding cardio barely dents muscle and strength, but it does blunt power, more so in the same session. So LIFT keeps 6+ hours between lifting and kickboxing, keeps heavy legs 48 h away from sparring, uses the bike for zone 2, and puts plyos at the start of leg day when you're fresh.")
                block("Volume",
                      "Muscle grows best with 10–20 hard sets per muscle per week, each muscle trained twice. Quads get less because kickboxing already works them.")
                block("Readiness",
                      "Training form (fitness minus fatigue from gym and kickboxing), sleep, soreness, hours since your last hard session, and resting heart rate and HRV against your own normal. HRV uses your 7-day average, not one morning, and strap and Apple Watch readings are never mixed. FIGHT and LIFT share the result.")
                block("Rest between sets",
                      "2–3 minutes on big lifts keeps your reps and strength gains up, about a minute on smaller ones. The heart-rate \"ready\" cue never fires before 2 minutes on a big lift.")
                block("Before a fight",
                      "Two weeks out, sets are halved and jumps kept short, so you get fresher without losing strength. Legs go light in the final week. No lifting in the last 3 days.")
                block("Lighter weeks",
                      "Not on a fixed schedule. LIFT suggests one only when lifts start going backwards and readiness stays low.")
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
