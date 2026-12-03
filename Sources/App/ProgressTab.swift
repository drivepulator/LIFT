import SwiftUI
import Charts

struct ProgressTab: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: AppNav
    @State private var path: [String] = Demo.at("lift") ? [Demo.anchor ?? "bench"] : []
    @State private var selectedPart: Muscle? = Demo.at("part") ? Muscle(rawValue: Demo.anchor ?? "") : nil

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                SessionsList()
                    .opacity(nav.progressSegment == .sessions ? 1 : 0)
                    .allowsHitTesting(nav.progressSegment == .sessions)
                    .accessibilityHidden(nav.progressSegment != .sessions)
                trends
                    .opacity(nav.progressSegment == .trends ? 1 : 0)
                    .allowsHitTesting(nav.progressSegment == .trends)
                    .accessibilityHidden(nav.progressSegment != .trends)
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                Picker("Show", selection: $nav.progressSegment) {
                    Text("Sessions").tag(AppNav.ProgressSegment.sessions)
                    Text("Trends").tag(AppNav.ProgressSegment.trends)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.bar)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Progress")
            .familyToolbar()
            .navigationDestination(for: String.self) { id in LiftDetailView(exerciseID: id) }
        }
    }

    private var trends: some View {
            ScrollView {
                VStack(spacing: 16) {
                    if let p = store.profile {
                        let ratings = store.ratings
                        weeklyCard(p).id("week")
                        bodyParts(ratings, p).id("body")
                        lifts(ratings, p).id("lifts")
                        volume(p).id("volume")
                        load.id("load")
                        balance(ratings).id("balance")
                    }
                }
                .padding(16)
            }
            .demoScroll()
    }

    // MARK: Weekly review

    private func weeklyCard(_ p: Profile) -> some View {
        let w = Coach.weekly(profile: p, sessions: store.sessions, loadDays: store.loadDays)
        return Card {
            Text("THIS WEEK").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
            Text(w.focus).font(.title3.weight(.bold))
            ForEach(w.lines, id: \.self) { Text($0).font(.subheadline).foregroundStyle(.secondary) }
        }
    }

    // MARK: Body parts

    private func bodyParts(_ ratings: [Strength.LiftRating], _ p: Profile) -> some View {
        let parts = Strength.bodyParts(ratings)
        let scored = parts.compactMap(\.score)
        let overall = scored.isEmpty ? nil : Strength.level(score: scored.reduce(0, +) / Double(scored.count))
        let inPlan = Templates.rankedMuscles(plan: store.plan, profile: p)
        let weakest = parts.filter { $0.score != nil }.min { ($0.score ?? 0) < ($1.score ?? 0) }?.muscle
        let pick = selectedPart ?? weakest ?? .chest
        return Card {
            HStack {
                SectionTitle("Body parts")
                if let overall {
                    Text("Overall: \(overall.name)").font(.caption.weight(.heavy)).foregroundStyle(Theme.color(overall))
                }
            }
            BodyMapView(parts: parts, inPlan: inPlan, selected: Binding(get: { pick }, set: { selectedPart = $0 }))
            if let part = parts.first(where: { $0.muscle == pick }) {
                partDetail(part, inPlan: inPlan.contains(pick))
            }
            HStack(spacing: 10) {
                ForEach(StrengthLevel.allCases, id: \.self) { l in
                    HStack(spacing: 4) {
                        Circle().fill(Theme.color(l)).frame(width: 8, height: 8)
                        Text(l.name).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            if scored.isEmpty {
                Text("Log a few sessions and every body part gets a level.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func partDetail(_ part: Strength.BodyPartRating, inPlan: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(part.muscle.name).font(.headline)
                Spacer()
                Text(part.level?.name ?? (inPlan ? "No data yet" : "Not in your plan"))
                    .font(.subheadline.weight(.bold)).foregroundStyle(part.level == nil ? Color.secondary : Theme.color(part.level))
            }
            if part.score != nil { LevelBar(score: part.score) }
            Group {
                if let best = part.bestLift {
                    Text(best.exercise.primary.contains(part.muscle)
                         ? "From your \(best.exercise.name): \(best.e1RM.wtr) est. max."
                         : "Estimated from your \(best.exercise.name) until you log arm lifts.")
                } else if inPlan {
                    Text("Gets a level after your first session with a ranked lift for it.")
                } else if part.muscle == .quads {
                    Text("Kickboxing covers your legs, so the plan skips squats. Turn on light front squats in You → Training to rank them.")
                } else {
                    Text("None of your planned lifts rank this body part yet.")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: Lifts

    private func lifts(_ ratings: [Strength.LiftRating], _ p: Profile) -> some View {
        let trained = Set(store.sessions.flatMap(\.exerciseIDs))
        let others = ExerciseLibrary.all.filter { ex in
            trained.contains(ex.id) && ex.standard == nil && ex.unit == .reps
        }
        return Card {
            SectionTitle("Lift levels")
            if ratings.isEmpty {
                Text("Your levels show up after your first workout.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(ratings.sorted { $0.score > $1.score }) { r in
                NavigationLink(value: r.exercise.id) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(r.exercise.name).font(.headline)
                            Spacer()
                            Text(r.level.name).font(.subheadline.weight(.bold)).foregroundStyle(Theme.color(r.level))
                        }
                        LevelBar(score: r.score)
                        HStack {
                            Text("\(r.e1RM.wtr) est. max").font(.caption)
                            Spacer()
                            if let next = r.nextTarget, let lvl = r.level.next {
                                let weeks = Strength.weeksToNext(r, history: Strength.history(store.sessions, exerciseID: r.exercise.id, bodyWeight: p.bodyWeight))
                                Text("\(lvl.name) at \(next.wtr)" + (weeks.map { " · ~\($0) wk" } ?? ""))
                                    .font(.caption)
                            }
                        }
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
            if !others.isEmpty {
                MoreSection("Other lifts", key: "otherLifts") {
                    ForEach(others) { ex in
                        NavigationLink(value: ex.id) {
                            HStack { Text(ex.name); Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary) }
                                .frame(minHeight: 36)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: Volume

    private func volume(_ p: Profile) -> some View {
        let done = Volume.thisWeek(store.sessions)
        let planned = Volume.plannedRemaining(plan: store.plan, profile: p, sessions: store.sessions)
        let muscles = Muscle.allCases.filter { $0 != .core }
        return Card {
            SectionTitle("Hard sets this week")
            Chart {
                ForEach(muscles) { m in
                    let d = done[m] ?? 0
                    let total = d + (planned[m] ?? 0)
                    RectangleMark(xStart: .value("Low", m.weeklySetTarget.lowerBound), xEnd: .value("High", m.weeklySetTarget.upperBound),
                                  y: .value("Muscle", m.name), height: .ratio(0.8))
                        .foregroundStyle(Color.green.opacity(0.15))
                    if total > d {
                        BarMark(xStart: .value("Done", d), xEnd: .value("Planned", min(total, 22)), y: .value("Muscle", m.name), height: .ratio(0.5))
                            .foregroundStyle(Color.white.opacity(0.18))
                    }
                    BarMark(xStart: .value("Start", 0), xEnd: .value("Done", min(d, 22)), y: .value("Muscle", m.name), height: .ratio(0.5))
                        .foregroundStyle(d >= m.weeklySetTarget.lowerBound ? Color.green : Theme.accent)
                }
            }
            .chartXScale(domain: 0...22)
            .frame(height: 260)
            Text("Solid = done, faded = still planned this week. Green band = the range that builds muscle. Quads and neck need less: kickboxing covers some of it.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Load

    private var load: some View {
        let days = Array(store.loadDays.suffix(28))
        let acwr = Load.acuteChronic(store.loadDays)
        return Card {
            SectionTitle("Training load: gym + kickboxing")
            Chart {
                ForEach(days) { d in
                    BarMark(x: .value("Day", d.date, unit: .day), y: .value("Load", d.fight))
                        .foregroundStyle(by: .value("Type", "Kickboxing"))
                    BarMark(x: .value("Day", d.date, unit: .day), y: .value("Load", d.gym))
                        .foregroundStyle(by: .value("Type", "Gym"))
                }
            }
            .chartForegroundStyleScale(["Kickboxing": Color.orange, "Gym": Theme.accent])
            .frame(height: 180)
            if let last = days.last {
                HStack {
                    metric("Fitness", Int(last.fitness))
                    metric("Fatigue", Int(last.fatigue))
                    metric("Form", Int(last.form))
                }
            }
            if let acwr {
                Text(acwr > 1.5 ? "This week is a big jump on your usual (\(Int(acwr * 100)) %). Ease off."
                     : (acwr < 0.8 ? "Lighter than usual (\(Int(acwr * 100)) %). Fine for recovery, not for long." : "Load is steady (\(Int(acwr * 100)) % of usual)."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func metric(_ name: String, _ v: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(v)").font(Theme.number(20))
            Text(name).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Balance

    @ViewBuilder private func balance(_ ratings: [Strength.LiftRating]) -> some View {
        let notes = Strength.balance(ratings)
        if !notes.isEmpty {
            Card {
                SectionTitle("Balance")
                ForEach(notes) { n in
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.title).font(.headline)
                            Text(n.detail).font(.subheadline).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: n.isGood ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(n.isGood ? Color.green : Color.orange)
                    }
                }
            }
        }
    }
}

/// Five segments, one per level, filled to the score.
struct LevelBar: View {
    let score: Double?

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                HStack(spacing: 2) {
                    ForEach(StrengthLevel.allCases, id: \.self) { l in
                        Rectangle().fill(Theme.color(l).opacity(0.2))
                    }
                }
                Rectangle()
                    .fill(Theme.color(score.map { Strength.level(score: $0) }))
                    .frame(width: g.size.width * CGFloat(min(100, max(0, score ?? 0)) / 100))
            }
            .clipShape(Capsule())
        }
        .frame(height: 8)
    }
}

/// One lift: e1RM over time with the level bands behind it.
struct LiftDetailView: View {
    struct Band: Identifiable {
        let level: StrengthLevel
        let low: Double
        let high: Double
        var id: Int { level.rawValue }
    }

    let exerciseID: String
    @EnvironmentObject private var store: Store

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let ex = ExerciseLibrary.get(exerciseID), let p = store.profile {
                    let pts = Strength.history(store.sessions, exerciseID: ex.id, bodyWeight: p.bodyWeight)
                    let t = Strength.thresholds(for: ex, sex: p.sex, bodyWeight: p.bodyWeight)
                    let best = pts.map(\.e1RM).max() ?? Strength.seededE1RM(p, exercise: ex)
                    Card {
                        Text(ex.name).font(.title.weight(.bold))
                        if let best, let r = Strength.rating(exercise: ex, e1RM: best, profile: p) {
                            Text("\(r.level.name) · \(best.wtr) estimated max")
                                .font(.headline).foregroundStyle(Theme.color(r.level))
                            Text(String(format: "%.2f × body weight", best / p.bodyWeight)).font(.subheadline).foregroundStyle(.secondary)
                            if let next = r.nextTarget, let lvl = r.level.next, let w = Strength.weeksToNext(r, history: pts) {
                                Text("\(lvl.name) at \(next.wtr): about \(w) weeks at your rate.")
                                    .font(.subheadline)
                            }
                        } else if let best {
                            Text("\(best.wtr) estimated max").font(.headline)
                        }
                        Text(ex.cue).font(.caption).foregroundStyle(.secondary)
                    }
                    if !pts.isEmpty { chart(pts, thresholds: t) }
                    if Progression.isPlateaued(store.sessions, exerciseID: ex.id, bodyWeight: p.bodyWeight) {
                        Card {
                            Label("Stalled for 3 weeks", systemImage: "pause.circle.fill").font(.headline).foregroundStyle(.orange)
                            Text("Switch the rep range for a month (e.g. 8–12), check sleep and food, or swap in a variation from the logger's ••• menu.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if let t {
                        Card {
                            SectionTitle("Standards at \(p.bodyWeight.wtr) body weight")
                            ForEach(Array(StrengthLevel.allCases.dropFirst().enumerated()), id: \.offset) { i, l in
                                HStack {
                                    Circle().fill(Theme.color(l)).frame(width: 10, height: 10)
                                    Text(l.name)
                                    Spacer()
                                    Text(t[i].wtr).font(.subheadline.monospacedDigit())
                                }
                            }
                            Text("Estimated one-rep max. Starting values from common bodyweight-ratio standards, scaled for body weight.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    private func chart(_ pts: [Strength.Point], thresholds: [Double]?) -> some View {
        let u = Units.current
        let maxY = u.show(max((pts.map(\.e1RM).max() ?? 0) * 1.15, (thresholds?.first ?? 0) * 1.1))
        let thresholds = thresholds?.map { u.show($0) }
        let bands: [Band] = (thresholds.map { t in
            [Band(level: .beginner, low: 0, high: t[0]), Band(level: .novice, low: t[0], high: t[1]),
             Band(level: .intermediate, low: t[1], high: t[2]), Band(level: .advanced, low: t[2], high: t[3]),
             Band(level: .elite, low: t[3], high: t[3] * 1.5)]
        } ?? []).filter { $0.low < maxY }
        let xStart = pts.first?.date ?? Date()
        let xEnd = max(pts.last?.date ?? Date(), xStart.addingTimeInterval(86_400))
        return Card {
            SectionTitle("Estimated max")
            Chart {
                ForEach(bands) { b in
                    RectangleMark(xStart: .value("Start", xStart), xEnd: .value("End", xEnd),
                                  yStart: .value("Low", b.low), yEnd: .value("High", min(b.high, maxY)))
                        .foregroundStyle(Theme.color(b.level).opacity(0.12))
                }
                ForEach(pts) { pt in
                    LineMark(x: .value("Date", pt.date), y: .value("Max", Units.current.show(pt.e1RM)))
                        .foregroundStyle(Theme.accent)
                    PointMark(x: .value("Date", pt.date), y: .value("Max", Units.current.show(pt.e1RM)))
                        .foregroundStyle(Theme.accent)
                }
            }
            .chartYScale(domain: 0...maxY)
            .frame(height: 220)
        }
    }
}

/// Every session, newest first, as cards (FIGHT's Record › Sessions).
struct SessionsList: View {
    @EnvironmentObject private var store: Store
    @State private var viewing: WorkoutSession?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if store.sessions.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "dumbbell").font(.largeTitle).foregroundStyle(.secondary)
                        Text("No workouts yet").font(.headline)
                        Text("Tap the blue Start button to log your first one.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                }
                ForEach(store.sessions.reversed()) { s in
                    Button { viewing = s } label: { SessionRow(session: s) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) { store.delete(s) }
                        }
                }
            }
            .padding(16)
        }
        .sheet(item: $viewing) { ReviewView(session: $0) }
    }
}

/// One session as a card: when, what, and the key numbers (same layout as FIGHT's LastSessionCard).
struct SessionRow: View {
    let session: WorkoutSession
    var title: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: session.sessionType.symbol)
                .font(.title3)
                .foregroundStyle(Theme.accent)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title ?? Self.when(session.start))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(session.sessionType.name).font(.headline).lineLimit(1)
                Text(Self.detail(session))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .card()
    }

    static func when(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.wide).day().month())
    }

    static func detail(_ s: WorkoutSession) -> String {
        var parts = ["\(Int(s.minutes)) min", "\(s.workSets.count) sets"]
        let tonnage = s.workSets.reduce(0.0) { $0 + $1.weight * Double($1.reps) }
        if tonnage > 0 { parts.append(Units.current.text(tonnage, decimals: false)) }
        if let avg = s.averageHR { parts.append("avg \(avg) bpm") }
        return parts.joined(separator: " · ")
    }
}
