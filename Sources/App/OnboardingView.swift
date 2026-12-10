import SwiftUI

/// First-run setup: a few big, skippable questions, then LIFT builds the week around kickboxing.
struct OnboardingView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var health: HealthKitManager
    @State private var step = 0
    @State private var p = Profile()
    @State private var hasFight = false
    @State private var fightDate = Calendar.current.date(byAdding: .weekOfYear, value: 8, to: Date()) ?? Date()

    /// When editing an existing profile from settings.
    var editing: Profile? = nil
    var onDone: (() -> Void)? = nil

    private let steps = 8

    var body: some View {
        VStack(spacing: 0) {
            if step > 0 {
                HStack {
                    Button { withAnimation { step -= 1 } } label: {
                        Image(systemName: "chevron.left").font(.headline).frame(width: 44, height: 44)
                    }
                    ProgressView(value: Double(step), total: Double(steps))
                        .tint(Theme.accent)
                    Color.clear.frame(width: 44, height: 44)
                }
                .padding(.horizontal)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    content
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(spacing: 10) {
                Button(step == steps ? "Let's go" : (step == 0 ? "Get started" : "Next")) { next() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canContinue)
                if skippable {
                    Button("Skip") { withAnimation { step += 1 } }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                }
            }
            .padding(20)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .onAppear {
            if let s = Demo.onboardingStep {
                step = s
                p = Demo.profile(createdAt: Date())
                p.name = ""
                hasFight = s == 7
                return
            }
            if let e = editing ?? store.profile {
                p = e
                hasFight = e.fightDate != nil
                if let d = e.fightDate { fightDate = d }
                if editing != nil { step = 1 }
            } else if p.unitRaw == nil {
                p.units = WeightUnit.regional
            }
            Units.current = p.units
        }
    }

    private var skippable: Bool { step == 6 || step == 7 }

    private var canContinue: Bool {
        switch step {
        case 1: return p.bodyWeight >= 35 && p.bodyWeight <= 250
        default: return true
        }
    }

    private func next() {
        if step < steps {
            withAnimation { step += 1 }
            return
        }
        p.fightDate = hasFight ? fightDate : nil
        p.maxHR = Profile.estimatedMaxHR(age: p.age)
        if editing == nil { p.createdAt = Date() }
        store.saveProfile(p)
        Feedback.play(.saved)
        onDone?()
    }

    @ViewBuilder private var content: some View {
        switch step {
        case 0: welcome
        case 1: aboutYou
        case 2: experience
        case 3: fightDays
        case 4: gymDays
        case 5: equipment
        case 6: knownLifts
        case 7: fight
        default: preview
        }
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 40)
            Image("AppLogo")
                .resizable()
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            Text("Get strong around your fight training.")
                .font(.title.weight(.bold))
            Text("Answer a few quick questions. LIFT plans your gym week around kickboxing, tells you what to lift, and ranks how strong you are.")
                .font(.body)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 12) {
                bullet("calendar", "A week that fits your kickboxing")
                bullet("hand.tap.fill", "One tap per set")
                bullet("rosette", "See your level on every lift")
                bullet("heart.fill", "Uses your FIGHT heart-rate strap")
            }
            .padding(.top, 8)
        }
    }

    private func bullet(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 28)
            Text(text).font(.headline)
        }
    }

    private var aboutYou: some View {
        VStack(alignment: .leading, spacing: 20) {
            header("About you", "Used to rank your lifts against people your size.")
            Picker("Sex", selection: $p.sex) {
                ForEach(Sex.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)

            Card {
                Text("Body weight").font(.subheadline).foregroundStyle(.secondary)
                Picker("Units", selection: Binding(get: { p.units }, set: { p.units = $0; Units.current = $0 })) {
                    ForEach(WeightUnit.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                BigStepper(value: Binding(get: { (p.units.show(p.bodyWeight) * 2).rounded() / 2 },
                                          set: { p.bodyWeight = p.units.toKg($0) }),
                           step: p.units == .kg ? 0.5 : 1, range: p.units == .kg ? 35...250 : 77...550, unit: p.units.label)
            }
            Card {
                Text("Age").font(.subheadline).foregroundStyle(.secondary)
                BigStepper(value: Binding(get: { Double(p.age) }, set: { p.age = Int($0) }), step: 1, range: 14...80, unit: "years")
            }
            TextField("First name (optional)", text: $p.name)
                .textContentType(.givenName)
                .padding(16)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var experience: some View {
        VStack(alignment: .leading, spacing: 12) {
            header("How long have you lifted?", "Sets your starting weights and how many jumps you do.")
            ForEach(Experience.allCases) { e in
                ChoiceRow(title: e.name, detail: e.detail, selected: p.experience == e) { p.experience = e }
            }
        }
    }

    private var fightDays: some View {
        VStack(alignment: .leading, spacing: 16) {
            header("When do you kickbox?", "Tap your training days. LIFT keeps leg work 48 h away from sparring.")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 7), spacing: 8) {
                ForEach(Weekday.ordered(), id: \.self) { d in
                    let on = p.fightSession(on: d) != nil
                    Button {
                        if on { p.fightSessions.removeAll { $0.weekday == d } }
                        else { p.fightSessions.append(FightSession(weekday: d, time: .evening, intensity: .hard)) }
                        p.fightSessions.sort { Weekday.position($0.weekday) < Weekday.position($1.weekday) }
                        Feedback.play(.selection)
                    } label: {
                        Text(Weekday.short(d))
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(on ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(on ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            ForEach($p.fightSessions) { $f in
                Card {
                    Text(Weekday.long(f.weekday)).font(.headline)
                    Picker("Type", selection: $f.intensity) {
                        ForEach(FightIntensity.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Time", selection: $f.time) {
                        ForEach(TimeOfDay.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(f.intensity.detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            if p.fightSessions.isEmpty {
                Text("No kickboxing? That's fine, LIFT plans a normal gym week.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var gymDays: some View {
        VStack(alignment: .leading, spacing: 12) {
            header("How many gym days a week?", "On top of kickboxing. Fewer, better sessions beat burning out.")
            ChoiceRow(title: "2 days", detail: "Full body twice. Best if you kickbox 4+ times.", selected: p.gymDays == 2) { p.gymDays = 2 }
            ChoiceRow(title: "3 days", detail: "Upper twice, posterior chain + plyos once. Recommended.", selected: p.gymDays == 3) { p.gymDays = 3 }
            ChoiceRow(title: "4 days", detail: "Upper twice, legs twice. The second leg day is short and light.", selected: p.gymDays == 4) { p.gymDays = 4 }
        }
    }

    private var equipment: some View {
        VStack(alignment: .leading, spacing: 12) {
            header("Where do you train?", "LIFT only picks exercises you can do.")
            ForEach(GymSetup.allCases) { g in
                ChoiceRow(title: g.name, detail: g.detail, selected: p.setup == g) { p.setup = g }
            }
        }
    }

    private var knownLifts: some View {
        VStack(alignment: .leading, spacing: 16) {
            header("Know your numbers?", "A weight you can lift for 5 clean reps. Gives you a strength level from day one. Skip if unsure.")
            ForEach(seedLifts, id: \.id) { ex in
                Card {
                    Text(ex.name).font(.headline)
                    BigStepper(value: Binding(get: { p.units.show(p.seedWeights[ex.id] ?? 0).rounded(toStep: p.units.step(for: ex)) },
                                              set: { p.seedWeights[ex.id] = $0 > 0 ? p.units.toKg($0) : nil }),
                               step: p.units.step(for: ex) > 0 ? p.units.step(for: ex) : 2.5, range: 0...900,
                               unit: ex.isBodyweight ? "\(p.units.label) added" : p.units.label)
                    if ex.isBodyweight { Text("0 = bodyweight only").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private var seedLifts: [Exercise] {
        let ids = ["bench", "db_bench", "row", "db_row", "ohp", "db_ohp", "rdl", "db_rdl", "pull_up"]
        var seenMuscle = Set<String>()
        return ids.compactMap(ExerciseLibrary.get).filter { ex in
            guard ex.isAvailable(with: p.gear) else { return false }
            let key = ex.primary.first?.rawValue ?? ex.id
            return seenMuscle.insert(key + (ex.id == "pull_up" ? "v" : "")).inserted
        }
    }

    private var fight: some View {
        VStack(alignment: .leading, spacing: 16) {
            header("Got a fight coming up?", "LIFT tapers the gym in the last 3 weeks and stops lifting in fight week.")
            Toggle("I have a fight date", isOn: $hasFight)
                .font(.headline)
                .padding(16)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
            if hasFight {
                DatePicker("Fight date", selection: $fightDate, in: Date()..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding(8)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 16) {
            header("Your week", "Built around your kickboxing. Change it any time in You.")
            WeekPlanList(plan: WeekPlanner.plan(p))
            if health.isAvailable && !health.isAuthorized {
                Button {
                    Task { await health.requestAuthorization() }
                } label: {
                    Label("Connect Apple Health", systemImage: "heart.text.square.fill")
                }
                .buttonStyle(SecondaryButtonStyle())
                Text("Saves your lifts and reads kickboxing sessions from FIGHT or your watch, so the coach knows how hard your week was.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func header(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.largeTitle.weight(.bold))
            Text(subtitle).font(.body).foregroundStyle(.secondary)
        }
    }
}

/// Big −/+ number control: thumb-friendly, no keyboard.
struct BigStepper: View {
    @Binding var value: Double
    let step: Double
    let range: ClosedRange<Double>
    let unit: String

    var body: some View {
        HStack {
            stepButton("minus") { value = max(range.lowerBound, value - step) }
            Spacer()
            VStack(spacing: 0) {
                Text(value.kg).font(Theme.number(40))
                Text(unit).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            Spacer()
            stepButton("plus") { value = min(range.upperBound, value + step) }
        }
    }

    private func stepButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            Image(systemName: icon)
                .font(.title2.weight(.bold))
                .frame(width: 60, height: 60)
                .background(Theme.raised, in: Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
    }
}

/// The weekly plan as a simple list.
struct WeekPlanList: View {
    let plan: [DayPlan]
    var today: Int? = nil

    var body: some View {
        VStack(spacing: 8) {
            ForEach(plan.sorted { Weekday.position($0.weekday) < Weekday.position($1.weekday) }) { d in
                HStack(alignment: .top, spacing: 12) {
                    Text(Weekday.short(d.weekday))
                        .font(.subheadline.weight(.heavy))
                        .frame(width: 40, alignment: .leading)
                        .foregroundStyle(d.weekday == today ? Theme.accent : Color.primary)
                    VStack(alignment: .leading, spacing: 4) {
                        if let f = d.fight {
                            tag(f.intensity == .sparring ? "figure.boxing" : "figure.kickboxing",
                                "\(f.intensity.name) kickboxing · \(f.time.name.lowercased())", f.intensity == .sparring ? .red : .orange)
                        }
                        if let g = d.gym {
                            tag(g.symbol, g.name + (d.lightLegs ? " (light)" : "") + (d.gymTime.map { " · \($0.name.lowercased())" } ?? ""), Theme.accent)
                        }
                        if d.zone2 { tag("figure.indoor.cycle", "Zone 2 cardio, 20–40 min", .green) }
                        if d.isRest { tag("bed.double.fill", "Rest", .secondary) }
                    }
                    Spacer()
                }
                .padding(12)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(d.weekday == today ? Theme.accent : Color.clear, lineWidth: 2))
            }
        }
    }

    private func tag(_ icon: String, _ text: String, _ color: Color) -> some View {
        Label {
            Text(text).font(.subheadline.weight(.semibold))
        } icon: {
            Image(systemName: icon).foregroundStyle(color)
        }
    }
}
