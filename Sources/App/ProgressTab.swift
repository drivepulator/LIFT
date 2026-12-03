import SwiftUI
import Charts

struct ProgressTab: View {
    @EnvironmentObject private var store: Store
    @State private var path: [String] = Demo.at("lift") ? [Demo.anchor ?? "bench"] : []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 16) {
                    if let p = store.profile {
                        let ratings = store.ratings
                        weeklyCard(p).id("week")
                        bodyParts(ratings).id("body")
                        lifts(ratings, p).id("lifts")
                        volume.id("volume")
                        load.id("load")
                        balance(ratings).id("balance")
                    }
                }
                .padding(16)
            }
            .demoScroll()
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Progress")
            .navigationDestination(for: String.self) { id in LiftDetailView(exerciseID: id) }
        }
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

    private func bodyParts(_ ratings: [Strength.LiftRating]) -> some View {
        let parts = Strength.bodyParts(ratings)
        let scored = parts.compactMap(\.score)
        let overall = scored.isEmpty ? nil : Strength.level(score: scored.reduce(0, +) / Double(scored.count))
        return Card {
            HStack {
                SectionTitle("Body parts")
                if let overall {
                    Text("Overall: \(overall.name)").font(.caption.weight(.heavy)).foregroundStyle(Theme.color(overall))
                }
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(parts) { part in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(part.muscle.name).font(.subheadline.weight(.semibold))
                        Text(part.level?.name ?? "No data yet")
                            .font(.headline).foregroundStyle(Theme.color(part.level))
                        LevelBar(score: part.score)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            if scored.isEmpty {
                Text("Log a few sessions and every body part gets a level.").font(.caption).foregroundStyle(.secondary)
            }
        }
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
                            Text("\(r.e1RM.rounded().kg) kg est. max").font(.caption)
                            Spacer()
                            if let next = r.nextTarget, let lvl = r.level.next {
                                let weeks = Strength.weeksToNext(r, history: Strength.history(store.sessions, exerciseID: r.exercise.id, bodyWeight: p.bodyWeight))
                                Text("\(lvl.name) at \(next.rounded().kg) kg" + (weeks.map { " · ~\($0) wk" } ?? ""))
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

    private var volume: some View {
        let vol = Volume.thisWeek(store.sessions)
        let muscles = Muscle.allCases.filter { $0 != .core }
        return Card {
            SectionTitle("Hard sets this week")
            Chart {
                ForEach(muscles) { m in
                    RectangleMark(xStart: .value("Low", m.weeklySetTarget.lowerBound), xEnd: .value("High", m.weeklySetTarget.upperBound),
                                  y: .value("Muscle", m.name), height: .ratio(0.8))
                        .foregroundStyle(Color.green.opacity(0.15))
                    BarMark(x: .value("Sets", vol[m] ?? 0), y: .value("Muscle", m.name), height: .ratio(0.5))
                        .foregroundStyle((vol[m] ?? 0) >= m.weeklySetTarget.lowerBound ? Color.green : Theme.accent)
                }
            }
            .chartXScale(domain: 0...22)
            .frame(height: 260)
            Text("Green band = the range that builds muscle. Quads and neck need less: kickboxing covers some of it.")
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
                            Text("\(r.level.name) · \(best.rounded().kg) kg estimated max")
                                .font(.headline).foregroundStyle(Theme.color(r.level))
                            Text(String(format: "%.2f × body weight", best / p.bodyWeight)).font(.subheadline).foregroundStyle(.secondary)
                            if let next = r.nextTarget, let lvl = r.level.next, let w = Strength.weeksToNext(r, history: pts) {
                                Text("\(lvl.name) at \(next.rounded().kg) kg: about \(w) weeks at your rate.")
                                    .font(.subheadline)
                            }
                        } else if let best {
                            Text("\(best.rounded().kg) kg estimated max").font(.headline)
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
                            SectionTitle("Standards at \(p.bodyWeight.kg) kg body weight")
                            ForEach(Array(StrengthLevel.allCases.dropFirst().enumerated()), id: \.offset) { i, l in
                                HStack {
                                    Circle().fill(Theme.color(l)).frame(width: 10, height: 10)
                                    Text(l.name)
                                    Spacer()
                                    Text("\(t[i].rounded().kg) kg").font(.subheadline.monospacedDigit())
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
        let maxY = max((pts.map(\.e1RM).max() ?? 0) * 1.15, (thresholds?.first ?? 0) * 1.1)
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
                    LineMark(x: .value("Date", pt.date), y: .value("kg", pt.e1RM))
                        .foregroundStyle(Theme.accent)
                    PointMark(x: .value("Date", pt.date), y: .value("kg", pt.e1RM))
                        .foregroundStyle(Theme.accent)
                }
            }
            .chartYScale(domain: 0...maxY)
            .frame(height: 220)
        }
    }
}
