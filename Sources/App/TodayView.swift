import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var monitor: HeartRateMonitor
    let start: (SessionType, SessionMode, Bool) -> Void

    @State private var showCheck = false
    @State private var showPicker = false
    @State private var showWeek = false
    @State private var viewing: WorkoutSession?
    @State private var weighInKg: Double?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    coachCard(store.advice, store.readiness)
                    if monitor.isConnected {
                        LiveZoneBand(bpm: monitor.bpm, maxHR: store.profile?.maxHR ?? 190, average: 0, maximum: 0, showStats: false)
                    }
                    weekStrip.id("week")
                    if let profile = store.profile,
                       let deload = Coach.deloadSuggestion(profile: profile, sessions: store.sessions, recentReadiness: store.recentReadiness) {
                        deloadCard(deload, profile)
                    }
                    if let c = store.cut { cutCard(c) }
                    if let p = store.profile, BodyWeight.due(store.weighIns), !Demo.isActive { weighInCard(p) }
                    if let d = store.profile?.fightDate, d > Date() { fightCard(d) }
                    if let last = store.sessions.last {
                        Button { viewing = last } label: {
                            SessionRow(session: last, title: "Last session · " + SessionRow.when(last.start))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .demoScroll()
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Today")
            .familyToolbar(demoStrap: true)
            .task {
                if Demo.at("check") { showCheck = true }
                if Demo.at("picker") { showPicker = true }
                if Demo.at("today") && Demo.anchor == "plan" { showWeek = true }
            }
            .sheet(isPresented: $showCheck) { MorningCheckView() }
            .sheet(item: $viewing) { ReviewView(session: $0) }
            .sheet(isPresented: $showWeek) { weekSheet }
            .confirmationDialog("Pick a session", isPresented: $showPicker, titleVisibility: .visible) {
                ForEach(SessionType.menu(gymDays: store.profile?.gymDays ?? 3)) { t in
                    Button(t.name) { start(t, .normal, false) }
                }
            }
        }
    }

    // MARK: Cards

    /// Making weight: where you are, where you need to be, and how fast it's coming off.
    private func cutCard(_ c: CutStatus) -> some View {
        let u = store.profile?.units ?? .kg
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("WEIGHT CUT").font(.caption.weight(.heavy)).foregroundStyle(.orange)
                Spacer()
                Text("\(c.daysLeft) days").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            }
            HStack {
                BigNumber(value: u.number(c.current), label: "now (\(u.label))")
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                BigNumber(value: u.number(c.target), label: "weigh-in")
                BigNumber(value: c.rate.map { String(format: "%+.1f%%", $0 * 100) } ?? "--", label: "per week")
            }
            Text(c.advice).font(.subheadline).foregroundStyle(.secondary)
        }
        .card(tint: c.tooFast ? .orange : nil)
    }

    /// Once a week: what do you weigh? Pre-filled with the last value.
    private func weighInCard(_ p: Profile) -> some View {
        let value = weighInKg ?? p.bodyWeight
        return VStack(alignment: .leading, spacing: 10) {
            Text("WEEKLY WEIGH-IN").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
            Text("Morning, after the toilet, before food. Keeps your strength levels honest.")
                .font(.subheadline).foregroundStyle(.secondary)
            BigStepper(value: Binding(get: { p.units.show(value) }, set: { weighInKg = p.units.toKg($0) }),
                       step: p.units == .kg ? 0.1 : 0.2, range: p.units == .kg ? 35...250 : 77...550, unit: p.units.label)
            Button("Save weight") {
                store.logWeight(value)
                weighInKg = nil
                Feedback.play(.saved)
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .card()
    }

    private func coachCard(_ a: TodayAdvice, _ r: Readiness) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("COACH").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
                        if a.mode != .normal {
                            Text(a.mode.label).font(.caption.weight(.bold))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Theme.raised, in: Capsule())
                        }
                    }
                    Text(a.title).font(.title2.weight(.bold))
                }
                Spacer()
                readinessRing(r)
            }
            Text(a.message).font(.subheadline).foregroundStyle(.secondary)
            if store.todayCheck == nil {
                Button { showCheck = true } label: {
                    Label("Take your 10-second morning check", systemImage: "heart.text.square")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(.pink)
            }
            if let reason = a.reasons.first(where: { !$0.isEmpty }) {
                Label {
                    Text(reason).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lightbulb.fill").foregroundStyle(.yellow)
                }
            }
            if let s = a.session {
                if s != .zone2, let p = store.profile {
                    let ex = SessionFit.fit(Templates.build(s, profile: p, light: a.light, mode: a.mode), limit: p.sessionMinutes)
                    Text(ex.compactMap { $0.exercise?.name }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
                Button {
                    start(s, a.mode, a.light)
                } label: {
                    Label("Start \(s == .zone2 ? "cardio" : "workout")", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            Button(a.session == nil ? "Train anyway" : "Do something else") { showPicker = true }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .card()
    }

    private func readinessRing(_ r: Readiness) -> some View {
        Button { showCheck = true } label: {
            VStack(spacing: 4) {
                ZStack {
                    Circle().stroke(Theme.raised, lineWidth: 6)
                    Circle().trim(from: 0, to: CGFloat(r.score) / 100)
                        .stroke(Theme.color(r.verdict), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(r.score)").font(Theme.number(18))
                }
                .frame(width: 52, height: 52)
                Text(r.verdict.title).font(.caption2.weight(.bold)).foregroundStyle(Theme.color(r.verdict))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Readiness \(r.score), \(r.verdict.title)")
        .id("readiness")
    }

    /// FIGHT's week strip: a dot per day, filled when you trained, with what's planned underneath.
    private var weekStrip: some View {
        let cal = Calendar.current
        let start = Volume.weekStart(Date())
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
        let week = store.sessions.filter { $0.start >= start }
        let minutes = Int(week.reduce(0) { $0 + $1.minutes })
        return Button { showWeek = true } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("This week").font(.headline)
                    Spacer()
                    Text("\(week.count) session\(week.count == 1 ? "" : "s") · \(minutes) min")
                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                HStack(spacing: 0) {
                    ForEach(days, id: \.self) { day in
                        let trained = week.contains { cal.isDate($0.start, inSameDayAs: day) }
                        let today = cal.isDateInToday(day)
                        let plan = store.plan.first { $0.weekday == Weekday.of(day, calendar: cal) }
                        VStack(spacing: 6) {
                            Text(day.formatted(.dateTime.weekday(.narrow)))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(today ? Theme.accent : .secondary)
                            Circle()
                                .fill(trained ? Theme.accent : Color.secondary.opacity(0.18))
                                .overlay(Circle().strokeBorder(today && !trained ? Theme.accent : .clear, lineWidth: 2))
                                .frame(width: 24, height: 24)
                            HStack(spacing: 1) {
                                if plan?.gym != nil {
                                    Image(systemName: "dumbbell.fill").foregroundStyle(Theme.accent.opacity(0.8))
                                }
                                if plan?.fight != nil {
                                    Image(systemName: "figure.kickboxing").foregroundStyle(.orange)
                                }
                            }
                            .font(.system(size: 9, weight: .bold))
                            .frame(height: 11)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("This week: \(week.count) sessions, \(minutes) minutes")
        .accessibilityHint("Opens your week plan")
    }

    private var weekSheet: some View {
        NavigationStack {
            ScrollView {
                WeekPlanList(plan: store.plan, today: Weekday.of(Date())).padding(16)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("This week")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showWeek = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func fightCard(_ date: Date) -> some View {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()),
                                                   to: Calendar.current.startOfDay(for: date)).day ?? 0
        return HStack(spacing: 12) {
            Image(systemName: "figure.kickboxing").font(.title3).foregroundStyle(.orange).frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("Fight night").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("\(days) day\(days == 1 ? "" : "s") to go").font(.headline)
                Text(days <= 10 ? "Gym is tapering: lighter, fewer sets." : "The gym tapers in the last 10 days.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .card()
    }

    private func deloadCard(_ text: String, _ profile: Profile) -> some View {
        Card {
            Label("Time for a lighter week", systemImage: "arrow.down.heart.fill").font(.headline)
            Text(text).font(.subheadline).foregroundStyle(.secondary)
            Button("Start deload week") {
                var p = profile
                p.deloadUntil = Date().addingTimeInterval(7 * 86_400)
                store.saveProfile(p)
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

}

// MARK: - Morning check

struct MorningCheckView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var monitor: HeartRateMonitor
    @Environment(\.dismiss) private var dismiss

    @State private var check = MorningCheck()
    @State private var sleep: Double = 7.5
    @State private var measuring = false
    @State private var measuredHere = false
    @State private var measureLeft = 60

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Card {
                        Text("Sleep last night").font(.subheadline).foregroundStyle(.secondary)
                        BigStepper(value: $sleep, step: 0.5, range: 0...14, unit: "hours")
                    }
                    Card {
                        Text("How sore are you?").font(.subheadline).foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            ForEach(1...5, id: \.self) { n in
                                Button { check.soreness = n; Feedback.play(.selection) } label: {
                                    VStack(spacing: 2) {
                                        Text("\(n)").font(.title3.weight(.bold))
                                        Text(n == 1 ? "Fresh" : (n == 5 ? "Wrecked" : " ")).font(.caption2)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 56)
                                    .background(check.soreness == n ? Theme.accent : Theme.raised, in: RoundedRectangle(cornerRadius: 12))
                                    .foregroundStyle(check.soreness == n ? Color.white : Color.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Toggle("Legs sore", isOn: $check.legsSore).font(.headline)
                    }
                    Card {
                        Text("Heart (optional)").font(.subheadline).foregroundStyle(.secondary)
                        if let rhr = check.restingHR { row("Resting HR", "\(rhr) bpm") }
                        if let hrv = check.hrv { row("HRV", "\(Int(hrv)) ms") }
                        if monitor.isConnected {
                            Button(measuring ? "Measuring… \(measureLeft) s, stay still" : "Measure with strap (60 s, lying down)") { measure() }
                                .buttonStyle(SecondaryButtonStyle())
                                .disabled(measuring)
                        } else if check.restingHR == nil {
                            Text("Connect your strap, or wear an Apple Watch overnight, to add HRV.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Morning check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        check.sleepHours = sleep
                        check.date = Date()
                        store.saveCheck(check)
                        if measuredHere {
                            let c = check
                            Task { await health.saveMorning(restingHR: c.restingHR, at: c.date) }
                        }
                        Feedback.play(.saved)
                        dismiss()
                    }
                    .bold()
                }
            }
            .task {
                if let c = store.todayCheck { check = c; sleep = c.sleepHours ?? sleep }
                if health.isAuthorized {
                    if check.sleepHours == nil, let s = await health.lastNightSleep() { sleep = (s * 2).rounded() / 2 }
                    let v = await health.morningVitals()
                    if check.hrv == nil, let h = v.hrv { check.hrv = h; check.hrvMethod = "sdnn" }
                    if check.restingHR == nil { check.restingHR = v.restingHR }
                }
            }
        }
    }

    private func row(_ a: String, _ b: String) -> some View {
        HStack { Text(a); Spacer(); Text(b).font(.headline.monospacedDigit()) }
    }

    /// 60 s of beat-to-beat data → RMSSD and average heart rate.
    private func measure() {
        Task { @MainActor in
            measuring = true
            let startCount = monitor.rrCount
            var hrs: [Int] = []
            for left in stride(from: 60, to: 0, by: -1) {
                measureLeft = left
                try? await Task.sleep(for: .seconds(1))
                if monitor.bpm > 0 { hrs.append(monitor.bpm) }
            }
            measuring = false
            let n = min(monitor.rr.count, monitor.rrCount - startCount)
            if let v = HRV.rmssd(Array(monitor.rr.suffix(n))) { check.hrv = v; check.hrvMethod = "rmssd" }
            if !hrs.isEmpty { check.restingHR = hrs.sorted()[hrs.count / 4] }
            measuredHere = true
            Feedback.play(.saved)
        }
    }
}

enum HRV {
    /// RMSSD of RR intervals (ms), dropping obvious artefacts.
    static func rmssd(_ rr: [Double]) -> Double? {
        let clean = rr.filter { $0 > 300 && $0 < 2000 }
        guard clean.count >= 20 else { return nil }
        var diffs: [Double] = []
        for (a, b) in zip(clean, clean.dropFirst()) where abs(b - a) < 0.2 * a {
            diffs.append((b - a) * (b - a))
        }
        guard diffs.count >= 10 else { return nil }
        return sqrt(diffs.reduce(0, +) / Double(diffs.count))
    }
}

// MARK: - Strap pairing

struct StrapView: View {
    @EnvironmentObject private var monitor: HeartRateMonitor
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if monitor.isConnected {
                    Section {
                        HStack {
                            Image(systemName: "heart.fill").foregroundStyle(.red)
                            Text(monitor.deviceName ?? "Strap").font(.headline)
                            Spacer()
                            Text("\(monitor.bpm) bpm").font(.headline.monospacedDigit())
                        }
                        Button("Forget this strap", role: .destructive) { monitor.forget() }
                    }
                } else {
                    Section {
                        HStack {
                            Text(monitor.state == .scanning ? "Looking for sensors…" : "Not connected")
                                .foregroundStyle(.secondary)
                            Spacer()
                            if monitor.state == .scanning || monitor.state == .connecting { ProgressView() }
                        }
                        if monitor.state != .scanning {
                            Button("Search again") { monitor.scan() }
                        }
                        if let p = monitor.problem {
                            Label(p, systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline).foregroundStyle(.orange)
                        }
                    }
                    let likely = monitor.found.filter(\.isLikely)
                    let other = monitor.found.filter { !$0.isLikely }
                    if !likely.isEmpty {
                        Section("Heart-rate sensors") {
                            ForEach(likely) { d in deviceRow(d) }
                        }
                    }
                    if !other.isEmpty {
                        Section {
                            DisclosureGroup("Other devices (\(other.count))") {
                                ForEach(other) { d in deviceRow(d) }
                            }
                        } footer: {
                            Text("If your sensor shows a different name, it may be in here.")
                        }
                    }
                    Section {
                        Label("Garmin watch: on the watch, open heart rate and turn on Broadcast Heart Rate (or Broadcast During Activity), then come back here.",
                              systemImage: "applewatch.radiowaves.left.and.right")
                            .font(.subheadline)
                    } footer: {
                        Text("Straps: wet the strap and put it on. Works with Polar, Garmin, Wahoo, Coospo and watches broadcasting heart rate. Same sensor as FIGHT. LIFT connects by itself when it finds the one you used before.")
                    }
                }
            }
            .navigationTitle("Heart-rate strap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { if !Demo.isActive { monitor.autoConnect() } }
        }
    }

    private func deviceRow(_ d: HeartRateMonitor.Device) -> some View {
        Button { monitor.connect(d) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.name).foregroundStyle(.primary)
                    Text(d.alreadyConnected ? "Connected to this phone" : d.advertisesHR ? "Sends heart rate" : "Possible sensor")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "wifi", variableValue: min(1, max(0, Double(d.rssi + 100) / 50)))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
