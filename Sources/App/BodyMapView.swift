import SwiftUI

/// Front and back figure, each region coloured by its strength level. Tap a region for details.
struct BodyMapView: View {
    let parts: [Strength.BodyPartRating]
    let inPlan: Set<Muscle>
    @Binding var selected: Muscle?

    var body: some View {
        HStack(spacing: 24) {
            figure(Self.front, label: "Front")
            figure(Self.back, label: "Back")
        }
        .frame(maxWidth: .infinity)
    }

    private func figure(_ regions: [Region], label: String) -> some View {
        VStack(spacing: 6) {
            GeometryReader { g in
                let s = min(g.size.width / 100, g.size.height / 220)
                let dx = (g.size.width - 100 * s) / 2
                ZStack(alignment: .topLeading) {
                    ForEach(regions) { r in
                        shape(r)
                            .fill(fill(r.muscle))
                            .overlay(shape(r).stroke(r.muscle != nil && r.muscle == selected ? Color.white : Color.black.opacity(0.35),
                                                     lineWidth: r.muscle != nil && r.muscle == selected ? 2 : 1))
                            .frame(width: r.rect.width * s, height: r.rect.height * s)
                            .offset(x: dx + r.rect.minX * s, y: r.rect.minY * s)
                            .onTapGesture {
                                guard let m = r.muscle else { return }
                                Feedback.play(.selection)
                                selected = m
                            }
                    }
                }
            }
            .aspectRatio(100 / 220, contentMode: .fit)
            .frame(maxHeight: 240)
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func shape(_ r: Region) -> AnyShape {
        switch r.kind {
        case .ellipse: return AnyShape(Ellipse())
        case .capsule: return AnyShape(Capsule())
        case .rounded: return AnyShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func fill(_ m: Muscle?) -> Color {
        guard let m else { return Color(white: 0.22) }
        guard let part = parts.first(where: { $0.muscle == m }) else { return Color(white: 0.22) }
        if part.score == nil { return inPlan.contains(m) ? Color(white: 0.32) : Color(white: 0.18) }
        let c = Theme.color(part.level)
        return selected == nil || selected == m ? c : c.opacity(0.55)
    }

    // MARK: Regions on a 100 × 220 canvas

    struct Region: Identifiable {
        enum Kind { case ellipse, capsule, rounded }
        let id: String
        let muscle: Muscle?
        let rect: CGRect
        let kind: Kind
        init(_ id: String, _ m: Muscle?, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ k: Kind = .rounded) {
            self.id = id; muscle = m; rect = CGRect(x: x, y: y, width: w, height: h); kind = k
        }
    }

    private static let common: [Region] = [
        Region("head", nil, 39, 0, 22, 26, .ellipse),
        Region("neck", nil, 44, 24, 12, 10),
        Region("shoulderL", .shoulders, 18, 32, 20, 18, .ellipse),
        Region("shoulderR", .shoulders, 62, 32, 20, 18, .ellipse),
        Region("forearmL", .arms, 6, 82, 11, 34, .capsule),
        Region("forearmR", .arms, 83, 82, 11, 34, .capsule),
        Region("shinL", nil, 30, 168, 15, 48, .capsule),
        Region("shinR", nil, 55, 168, 15, 48, .capsule)
    ]

    static let front: [Region] = common + [
        Region("chestL", .chest, 31, 38, 19, 22),
        Region("chestR", .chest, 50, 38, 19, 22),
        Region("abs", nil, 35, 62, 30, 38),
        Region("bicepL", .arms, 10, 50, 13, 32, .capsule),
        Region("bicepR", .arms, 77, 50, 13, 32, .capsule),
        Region("hips", nil, 32, 100, 36, 14),
        Region("quadL", .quads, 29, 112, 19, 56, .capsule),
        Region("quadR", .quads, 52, 112, 19, 56, .capsule)
    ]

    static let back: [Region] = common + [
        Region("traps", .back, 34, 30, 32, 14),
        Region("latL", .back, 30, 44, 20, 40),
        Region("latR", .back, 50, 44, 20, 40),
        Region("lowBack", .posteriorChain, 36, 84, 28, 16),
        Region("tricepL", .arms, 10, 50, 13, 32, .capsule),
        Region("tricepR", .arms, 77, 50, 13, 32, .capsule),
        Region("gluteL", .posteriorChain, 31, 100, 19, 20, .ellipse),
        Region("gluteR", .posteriorChain, 50, 100, 19, 20, .ellipse),
        Region("hamL", .posteriorChain, 29, 120, 19, 48, .capsule),
        Region("hamR", .posteriorChain, 52, 120, 19, 48, .capsule)
    ]
}
