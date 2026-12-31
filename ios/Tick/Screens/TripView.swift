import SwiftUI

/// Pick your bus: every button is a real departure, and the steps below change with it.
struct TripSheet: View {
    let plan: TripPlan
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Int? = nil      // minutes; nil = the one you're taking

    var body: some View {
        let p = (plan.dir == "to" ? app.morning(plan.dk) : app.afternoon(plan.dk)) ?? plan
        let w = picked.flatMap { x in p.ways.first { at(p, $0) == x } } ?? p.pick
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title(p, w)).face(.lead, .medium).foregroundStyle(pal.dim)
                    Text(IL.hhmm(at(p, w))).face(.number(104), .semibold).padding(.vertical, -6).padding(.leading, -5)
                        .contentTransition(.numericText()).animation(.snappy(duration: 0.2), value: w.id)
                    Text(result(p, w)).face(.body).foregroundStyle(late(p, w) ? pal.ink : pal.dim)
                        .fixedSize(horizontal: false, vertical: true).frame(minHeight: 46, alignment: .topLeading)
                }
                .padding(.horizontal, Look.side).padding(.top, 34)

                if p.ways.count > 1 {
                    Chips(all: p.ways.map { .init(id: at(p, $0), top: IL.hhmm(at(p, $0)), under: p.dir == "to" ? $0.bus.map { "Bus \($0.line)" } ?? "Train" : "home \(IL.hhmm($0.arrive))") },
                          on: at(p, w)) { picked = $0 }
                        .padding(.top, 14).padding(.bottom, 6)
                }

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(w.legs(p.dir, walk: app.commute.walk1)) { l in
                        PlanRow(icon: l.kind == .walk ? "figure.walk" : l.kind == .train ? "tram.fill" : "bus.fill", name: l.name, note: IL.span(max(1, l.end - l.at)), at: l.at)
                    }
                    PlanRow(icon: p.dir == "to" ? "book.fill" : "house.fill", name: p.dir == "to" ? "School" : "Home", at: w.arrive)
                    if let note = room(p, w) { Text(note).face(.small).foregroundStyle(pal.faint).padding(.top, 10).fixedSize(horizontal: false, vertical: true) }
                }
                .padding(.horizontal, Look.side).padding(.top, 14).padding(.bottom, 30)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom) {
            if w.id != p.pick.id {
                Button("Take this one") { Buzz.done(); app.choose(w, in: p); dismiss() }
                    .buttonStyle(MainButton()).padding(.horizontal, Look.side).padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .presentationDetents([.large])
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
}
