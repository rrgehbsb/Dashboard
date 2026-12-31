import SwiftUI

/// Pick your bus by turning the ruler: every tall mark is a real departure.
struct TripSheet: View {
    let plan: TripPlan
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var motor = RulerMotor(0, in: 0...1560, step: 1, bigStep: 60)
    @State private var ready = false
    private let per: CGFloat = 5

    var body: some View {
        let p = (plan.dir == "to" ? app.morning(plan.dk) : app.afternoon(plan.dk)) ?? plan
        let w = p.ways.min { abs(Double(at(p, $0)) - motor.value) < abs(Double(at(p, $1)) - motor.value) } ?? p.pick
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title(p, w)).face(.title)
                    Text(IL.hhmm(at(p, w))).face(.number(104)).padding(.top, -6).padding(.leading, -4)
                        .contentTransition(.numericText()).animation(.snappy(duration: 0.2), value: w.id)
                    Text(result(p, w)).face(.body).foregroundStyle(late(p, w) ? pal.ink : pal.dim)
                        .fixedSize(horizontal: false, vertical: true).frame(minHeight: 46, alignment: .topLeading)
                }
                .padding(.horizontal, Look.side).padding(.top, 34)

                RulerFace(value: motor.value, perUnit: per, step: 1, range: 0...1560, height: 112, base: 70, handHeight: 52,
                          mark: { u in mark(p, w, Int(u)) },
                          label: { u in Int(u) % 15 == 0 ? IL.hhmm(Int(u)) : nil },
                          extra: { ctx, size, x in lines(&ctx, size, x, p) })
                    .rulerDrag(motor, perUnit: per)
                    .padding(.top, 14)
                    .accessibilityElement().accessibilityLabel(plan.dir == "to" ? "Pick a bus" : "Pick a train")
                    .accessibilityValue(result(p, w))
                    .accessibilityAdjustableAction { d in
                        if let i = p.ways.firstIndex(of: w) { let j = min(max(0, i + (d == .increment ? 1 : -1)), p.ways.count - 1); motor.glide(to: Double(at(p, p.ways[j]))) }
                    }

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(w.legs(p.dir, walk: app.commute.walk1)) { l in
                        HStack(alignment: .firstTextBaseline, spacing: 18) {
                            Text(IL.hhmm(l.at)).face(.body).monospacedDigit().foregroundStyle(pal.faint)
                            Text(l.name).face(.body).foregroundStyle(l.kind == .walk ? pal.dim : pal.ink)
                            Spacer(minLength: 0)
                            Text(IL.span(max(1, l.end - l.at))).face(.small).foregroundStyle(pal.faint)
                        }
                        .padding(.vertical, 9)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 18) {
                        Text(IL.hhmm(w.arrive)).face(.body).monospacedDigit().foregroundStyle(pal.faint)
                        Text(p.dir == "to" ? "School" : "Home").face(.body)
                    }
                    .padding(.vertical, 9)
                    if let note = room(p, w) { Text(note).face(.small).foregroundStyle(pal.faint).padding(.top, 10).fixedSize(horizontal: false, vertical: true) }
                    if w.id != p.pick.id {
                        Button("Take this one") { Buzz.done(); app.choose(w, in: p); dismiss() }
                            .buttonStyle(MainButton()).padding(.top, 22)
                    }
                }
                .padding(.horizontal, Look.side).padding(.top, 14).padding(.bottom, 30)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.large])
        .onAppear {
            guard !ready else { return }
            ready = true
            let v = Double(at(p, p.pick))
            let all = p.ways.map { Double(at(p, $0)) }
            motor.range = (all.min() ?? v)...(all.max() ?? v)
            motor.edges = all
            motor.stops = all
            motor.place(v)
        }
    }

    private func at(_ p: TripPlan, _ w: Way) -> Int { w.bus.map { p.dir == "to" ? $0.at : w.train.dep } ?? w.train.dep }
    private func title(_ p: TripPlan, _ w: Way) -> String { p.dir == "to" ? w.bus.map { "Bus \($0.line) at" } ?? "Train at" : "Train home at" }
    private func late(_ p: TripPlan, _ w: Way) -> Bool { p.dir == "to" && w.arrive - p.times.start > p.times.lateOK }
    private func result(_ p: TripPlan, _ w: Way) -> String {
        guard p.dir == "to" else { return "Leave school \(IL.hhmm(w.leave)). Home \(IL.hhmm(w.arrive))." }
        let d = w.arrive - p.times.start
        let how = d < 0 ? "\(-d) min early." : d == 0 ? "Right on time." : d <= p.times.lateOK ? "\(d) min late, that’s ok." : "\(d) min late, that’s too late."
        return "At school \(IL.hhmm(w.arrive)). \(how)"
    }
    private func room(_ p: TripPlan, _ w: Way) -> String? {
        guard p.dir == "to", let s = w.busSafe else { return nil }
        return s < 0 ? "Tight: if the bus is as late as it often is, you miss this train." : "Even if the bus is late like it often is, you have \(s) min on the platform."
    }
    private func mark(_ p: TripPlan, _ w: Way, _ u: Int) -> Mark {
        if p.ways.contains(where: { at(p, $0) == u }) { return Mark(height: 38, opacity: 1, width: 3) }
        return Mark(height: u % 5 == 0 ? 12 : 6, opacity: u % 5 == 0 ? 0.4 : 0.22, width: 1.5)
    }
    private func lines(_ ctx: inout GraphicsContext, _ size: CGSize, _ x: (Double) -> CGFloat, _ p: TripPlan) {
        for w in p.ways {
            let px = x(Double(at(p, w)))
            guard px > Look.side + 4, px < size.width + 20 else { continue }
            ctx.draw(Text(p.dir == "to" ? (w.bus?.line ?? "Train") : "Train").font(.system(size: 15, weight: .semibold)).foregroundStyle(pal.ink), at: CGPoint(x: px, y: 18), anchor: .center)
        }
    }
}
