import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var monitor: HeartRateMonitor
    let start: (SessionType, SessionMode, Bool) -> Void

    @State private var showCheck = false
    @State private var showStrap = false
    @State private var showPicker = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    let advice = store.advice
                    let readiness = store.readiness
                    coachCard(advice, readiness)
                    readinessCard(readiness).id("readiness")
                    if let profile = store.profile,
                       let deload = Coach.deloadSuggestion(profile: profile, sessions: store.sessions, recentReadiness: []) {
                        deloadCard(deload, profile)
                    }
                    strapRow
                    VStack(spacing: 8) {
                        SectionTitle("This week")
                        WeekPlanList(plan: store.plan, today: Weekday.of(Date()))
                    }
                    .id("week")
                }
                .padding(16)
            }
            .demoScroll()
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(greeting)
            .task {
                if Demo.at("check") { showCheck = true }
                if Demo.at("strap") { showStrap = true }
                if Demo.at("picker") { showPicker = true }
            }
            .sheet(isPresented: $showCheck) { MorningCheckView() }
            .sheet(isPresented: $showStrap) { StrapView() }
            .confirmationDialog("Pick a session", isPresented: $showPicker, titleVisibility: .visible) {
                ForEach(SessionType.rotation(gymDays: store.profile?.gymDays ?? 3) + [.zone2]) { t in
                    Button(t.name) { start(t, .normal, false) }
                }
            }
        }
    }

    private var greeting: String {
        let name = store.profile?.name ?? ""
        return name.isEmpty ? "Today" : "Hey \(name)"
    }

    // MARK: Cards

    private func coachCard(_ a: TodayAdvice, _ r: Readiness) -> some View {
        Card {
            HStack {
                Text("COACH").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
                Spacer()
                if a.mode != .normal {
                    Text(a.mode.label).font(.caption.weight(.bold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.raised, in: Capsule())
                }
            }
            Text(a.title).font(.title.weight(.bold))
            Text(a.message).font(.body).foregroundStyle(.secondary)
            if !a.reasons.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(a.reasons.filter { !$0.isEmpty }, id: \.self) { reason in
                            Text(reason).font(.caption.weight(.semibold))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Theme.raised, in: Capsule())
                        }
                    }
                }
            }
            if let s = a.session {
                if s != .zone2, let p = store.profile {
                    let ex = Templates.build(s, profile: p, light: a.light, mode: a.mode)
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
    }

    private func readinessCard(_ r: Readiness) -> some View {
        Button { showCheck = true } label: {
            Card {
                HStack(spacing: 16) {
                    ZStack {
                        Circle().stroke(Theme.raised, lineWidth: 8)
                        Circle().trim(from: 0, to: CGFloat(r.score) / 100)
                            .stroke(Theme.color(r.verdict), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(r.score)").font(Theme.number(24))
                    }
                    .frame(width: 70, height: 70)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Readiness").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                        Text(r.verdict.title).font(.title3.weight(.bold)).foregroundStyle(Theme.color(r.verdict))
                        Text(store.todayCheck == nil ? "Tap for a 10-second morning check" : r.parts.map(\.name).joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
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

    private var strapRow: some View {
        Button { showStrap = true } label: {
            HStack {
                Image(systemName: "heart.fill").foregroundStyle(monitor.isConnected ? Color.red : Color.secondary)
                if monitor.isConnected {
                    Text(monitor.deviceName ?? "Strap").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(monitor.bpm > 0 ? "\(monitor.bpm) bpm" : "--").font(.subheadline.monospacedDigit())
                } else {
                    Text("Connect heart-rate strap").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("Optional").font(.caption).foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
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
                                Button { check.soreness = n; Haptics.tap() } label: {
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
                            Task { await health.saveMorning(restingHR: c.restingHR, rmssd: c.hrv, at: c.date) }
                        }
                        Haptics.success()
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
                    if check.hrv == nil { check.hrv = v.hrv }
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
            if let v = HRV.rmssd(Array(monitor.rr.suffix(n))) { check.hrv = v }
            if !hrs.isEmpty { check.restingHR = hrs.sorted()[hrs.count / 4] }
            measuredHere = true
            Haptics.success()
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
                        Button(monitor.state == .scanning ? "Searching…" : "Search for straps") { monitor.scan() }
                            .disabled(monitor.state == .scanning)
                        ForEach(monitor.found) { d in
                            Button {
                                monitor.connect(d)
                            } label: {
                                HStack {
                                    Text(d.name)
                                    Spacer()
                                    if monitor.state == .connecting { ProgressView() }
                                }
                            }
                        }
                    } footer: {
                        Text("Wet the strap, put it on, then search. Works with Polar, Garmin, Wahoo, Coospo and watches broadcasting heart rate. Same strap as FIGHT.")
                    }
                }
            }
            .navigationTitle("Heart-rate strap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { if !Demo.isActive { monitor.start() } }
        }
    }
}
