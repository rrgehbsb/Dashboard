import SwiftUI

/// One set at a time: the lift, the weight, one big button. After it, the rest counts down
/// in the same place.
struct GymView: View {
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var sheet: Sheet?
    /// The set you just ticked stays on the page until its check is drawn.
    @State private var held: Next?
    enum Sheet: Identifiable {
        case one(String, Int), lift(String), plan
        var id: String { switch self { case .one(let l, let i): "one\(l)\(i)"; case .lift(let l): "lift\(l)"; case .plan: "plan" } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let w = app.workout {
                    TopLine { name(w) }
                    if let n = held ?? app.next { doing(n, w) } else { after(w) }
                    gains.padding(.horizontal, Look.side).padding(.top, 36)
                } else {
                    TopLine { Text(IL.longDate(IL.today)).face(.lead, .semibold).foregroundStyle(pal.ink) }
                    NoPlan().padding(.horizontal, Look.side)
                }
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(pal.ink)
        .refreshable { await app.wake() }
        .sheet(item: $sheet) { s in
            Group {
                switch s {
                case .one(let l, let i): if let x = find(l) { OneSet(lift: x, i: i) }
                case .lift(let l): if let x = find(l) { LiftSheet(lift: x) }
                case .plan: NavigationStack { PlanPage(root: true) }
                }
            }
            .sheetLook(pal, app)
        }
        .task {
            guard app.demo, let l = UserDefaults.standard.string(forKey: "lift") else { return }
            try? await Task.sleep(nanoseconds: 900_000_000)
            if l == "plan" { sheet = .plan } else if l.hasPrefix("one") { sheet = .one(app.workout?.lifts.first?.id ?? "", 0) } else { sheet = .lift(l) }
        }
    }
    private func find(_ id: String) -> Lift? { app.workouts.flatMap(\.lifts).first { $0.id == id } }

    /// Which workout: tap to do another one, or to change the plan.
    private func name(_ w: Workout) -> some View {
        Menu {
            ForEach(app.workouts) { x in
                Button { Buzz.tap(); withAnimation(Look.quick) { app.pick(x) } } label: { if x.id == w.id { Label(x.name, systemImage: "checkmark") } else { Text(x.name) } }
            }
            Divider()
            Button("Change my workouts") { sheet = .plan }
        } label: {
            HStack(spacing: 5) {
                Text(w.name).face(.lead, .semibold)
                Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(pal.dim)
            }
            .foregroundStyle(pal.ink).frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Workout: \(w.name)")
    }

    // MARK: a set, or the rest before it

    @ViewBuilder private func doing(_ n: Next, _ w: Workout) -> some View {
        let r = held == nil ? app.resting : nil
        ZStack(alignment: .top) {
            if let r { RestHead(next: n, rest: r).transition(.opacity) }
            else { SetHead(next: n) { sheet = .lift(n.lift.id) }.id(n.lift.id).transition(.opacity) }
        }
        DoneButton(ticked: held != nil) { tick(n) }.padding(.horizontal, Look.side).padding(.top, 10)
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                if r != nil, let l = app.lastSet {
                    RulerField(label: "You got", value: Int(l.val.r), range: 0...40, step: 1, big: 5, text: { $0 == 1 ? "1 rep" : "\($0) reps" }) { v in app.fix(l.lift, l.set, SetVal(w: l.val.w, r: Double(v))) }
                        .id("\(l.lift.id)\(l.set)").transition(.opacity)
                } else if n.lift.gear == .bar, let kg = n.w, kg >= Lifts.bar { PlateBar(kg: kg).padding(.horizontal, -Look.side).transition(.opacity) }
            }
            .padding(.top, 14)
            SetMarks(next: n) { sheet = .one(n.lift.id, $0) }.padding(.top, 10)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(w.lifts.filter { $0.id != n.lift.id }) { l in LiftRow(lift: l, w: w) { withAnimation(Look.spring) { app.pick(l) } } more: { sheet = .lift(l.id) } }
                if app.finish != nil { Button("That’s it for today") { Buzz.firm(); withAnimation(Look.spring) { app.stopHere(true) } }.face(.body).foregroundStyle(pal.dim).frame(minHeight: 52) }
            }
            .padding(.top, 18)
        }
        .padding(.horizontal, Look.side)
    }
    private func tick(_ n: Next) {
        guard held == nil else { return }
        Buzz.firm()
        withAnimation(Look.quick) { held = n }
        app.done()                                  // written down right away
        Task {
            try? await Task.sleep(nanoseconds: 520_000_000)
            Buzz.done()
            withAnimation(Look.spring) { held = nil }
        }
    }

    // MARK: done for today

    @ViewBuilder private func after(_ w: Workout) -> some View {
        let f = app.finish
        VStack(alignment: .leading, spacing: 0) {
            Text(f == nil ? w.name : "\(w.name), done in").face(.title).frame(minHeight: 46, alignment: .bottomLeading).padding(.top, 22)
            if let f {
                if f.minutes > 0 { Huge(text: String(f.minutes), unit: "min") } else { Huge(text: String(f.sets), unit: f.sets == 1 ? "set" : "sets") }
                Text(news(f)).face(.body).lineSpacing(2).fixedSize(horizontal: false, vertical: true).frame(minHeight: 48, alignment: .topLeading).padding(.top, -4)
                Effort(app: app, w: w).frame(height: 76).padding(.horizontal, -Look.side).padding(.top, 10)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(w.lifts) { l in LiftRow(lift: l, w: w) { withAnimation(Look.spring) { app.pick(l) } } more: { sheet = .lift(l.id) } }
            }
            .padding(.top, 14)
            if app.quit { Button("I’m not done yet") { Buzz.tap(); withAnimation(Look.spring) { app.stopHere(false) } }.face(.body).foregroundStyle(pal.dim).frame(minHeight: 52) }
            if let i = app.workouts.firstIndex(where: { $0.id == w.id }), app.workouts.count > 1 {
                ValueLine(label: "Next time", value: app.workouts[(i + 1) % app.workouts.count].name).padding(.top, 22)
            }
        }
        .padding(.horizontal, Look.side)
    }
    private func news(_ f: TankModel.Finish) -> String {
        let s = "\(f.sets) \(f.sets == 1 ? "set" : "sets")."
        return f.news.isEmpty ? s : "\(s) Your best ever on \(ListFormatter.localizedString(byJoining: f.news.map(\.name)))."
    }

    @ViewBuilder private var gains: some View {
        let g = app.gains
        if !g.isEmpty {
            Part(title: "Getting stronger") {
                ForEach(g, id: \.lift.id) { x in
                    Button { sheet = .lift(x.lift.id) } label: {
                        ValueLine(label: x.lift.name, value: x.now.w.map { a in "\(Gym.num(a)) \(x.lift.unit)\(x.was.w.map { a > $0 ? ", from \(Gym.num($0))" : " for \(Gym.num(x.now.r))" } ?? "")" } ?? "\(Gym.num(x.now.r)) reps, from \(Gym.num(x.was.r))")
                    }
                    .buttonStyle(PressRow())
                }
            }
        }
    }
}

// MARK: - the set

private struct SetHead: View {
    let next: Next
    let open: () -> Void
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var motor = RulerMotor(0, in: 0...500, step: 2.5, bigStep: 10, snap: 2.5)

    var body: some View {
        let l = next.lift, v = snapped, t = app.says(next)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: open) { Text(l.name).face(.lead, .medium).foregroundStyle(pal.dim).lineLimit(1).minimumScaleFactor(0.6) }.buttonStyle(PressRow())
                    .frame(minHeight: 30, alignment: .bottomLeading).padding(.top, 22).accessibilityHint("Shows how it’s going")
                Huge(text: Gym.num(v), unit: l.body ? (v == 1 ? "rep" : "reps") : l.gear == .hands ? "\(l.unit) each" : l.unit, value: v)
                    .animation(.snappy(duration: 0.16), value: v)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.todo).foregroundStyle(pal.ink).contentTransition(.numericText())
                    Text(t.why).foregroundStyle(pal.dim).fixedSize(horizontal: false, vertical: true)
                }
                .face(.body).frame(minHeight: 48, alignment: .topLeading).padding(.top, -4)
            }
            .padding(.horizontal, Look.side)
            TwoSteps(less: "minus", more: "plus", middle: app.lastTime(l).flatMap { p in l.body ? p.sets.map(\.r).max() : p.sets.compactMap(\.w).max() }.map { "Last time \(Gym.num($0))" } ?? "") { d in
                withAnimation(Look.quick) { app.turn(l, max(0, v + Double(d) * (l.body ? 1 : l.step))) }
            }
                .accessibilityElement().accessibilityLabel(l.body ? "Reps" : "Weight").accessibilityValue("\(Gym.num(v))")
                .accessibilityAdjustableAction { d in app.turn(l, max(0, v + (d == .increment ? l.step : -l.step) * (l.body ? 2 : 1))) }
        }
        .onAppear {
            motor.range = WeightRuler.range(l); motor.step = WeightRuler.step(l); motor.bigStep = WeightRuler.big(l); motor.snap = l.body ? 1 : l.step
            motor.place(value)
            motor.onSettle = { x in if abs(x - value) > 0.01 { withAnimation(Look.quick) { app.turn(l, x) } } }
        }
        .onChange(of: value) { _, x in
            motor.onSettle = { y in if abs(y - x) > 0.01 { withAnimation(Look.quick) { app.turn(l, y) } } }
            if !motor.moving, abs(motor.value - x) > 0.01 { motor.glide(to: x) }
        }
    }
    private var value: Double { next.w ?? Double(next.r) }
    private var snapped: Double { let s = next.lift.body ? 1 : next.lift.step, r = WeightRuler.range(next.lift); return min(max((motor.value / s).rounded() * s, r.lowerBound), r.upperBound) }
}

/// The weight on the ruler. The hand is in the middle: you choose here, nothing runs.
struct WeightRuler: View {
    let lift: Lift
    let motor: RulerMotor
    var last: Double? = nil
    @Environment(\.pal) private var pal
    static func range(_ l: Lift) -> ClosedRange<Double> { switch l.gear { case .bar: 10...320; case .hands: 1...80; case .machine: 1...320; case .body: 1...60 } }
    static func step(_ l: Lift) -> Double { l.gear == .bar ? 2.5 : 1 }
    static func big(_ l: Lift) -> Double { l.gear == .bar ? 10 : 5 }
    static func per(_ l: Lift) -> CGFloat { switch l.gear { case .bar: 5.2; case .hands: 20; case .machine: 11; case .body: 22 } }

    var body: some View {
        let step = Self.step(lift), big = Self.big(lift), per = Self.per(lift)
        GeometryReader { g in
            RulerFace(value: motor.value, perUnit: per, step: step, range: Self.range(lift), handX: g.size.width / 2, height: 96, base: 56, handHeight: 48,
                      mark: { u in
                          let m = u.truncatingRemainder(dividingBy: big) == 0, half = u.truncatingRemainder(dividingBy: big / 2) == 0
                          return Mark(height: m ? 30 : half ? 20 : 13, opacity: m ? 0.8 : half ? 0.5 : 0.34)
                      },
                      label: { u in u.truncatingRemainder(dividingBy: big) == 0 ? Gym.num(u) : nil },
                      extra: { ctx, _, x in
                          // where you were last time
                          guard let last, abs(last - motor.value) > step * 0.4 else { return }
                          let p = x(last)
                          ctx.fill(Path(roundedRect: CGRect(x: p - 1.5, y: 56 - 38, width: 3, height: 38), cornerRadius: 1.5), with: .color(pal.ink.opacity(0.95)))
                          if abs(p - g.size.width / 2) > 26 { ctx.draw(Text("last").font(.system(size: 13, weight: .medium)).foregroundStyle(pal.faint), at: CGPoint(x: p, y: 8)) }
                      })
                .rulerDrag(motor, perUnit: per)
        }
        .frame(height: 96)
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
    }
}

/// What to put on one side of the bar, drawn the way you see it when you load it.
struct PlateBar: View {
    let kg: Double
    @Environment(\.pal) private var pal
    private struct Disc: Identifiable { let id: String; let kg: Double }
    private var discs: [Disc] {
        var n: [Double: Int] = [:]
        return Lifts.plates(kg).map { d in n[d, default: 0] += 1; return Disc(id: "\(d)-\(n[d]!)", kg: d) }
    }
    private static let look: [Double: (h: CGFloat, w: CGFloat)] = [25: (64, 12), 20: (64, 10), 15: (54, 9), 10: (44, 8), 5: (32, 7), 2.5: (24, 6), 1.25: (17, 5)]

    var body: some View {
        let l = discs
        HStack(alignment: .top, spacing: 0) {
            ZStack {
                Rectangle().fill(pal.hair).frame(height: 3)
                Capsule().fill(pal.ink.opacity(0.46)).frame(width: 5, height: 20).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(width: Look.side + 26, height: 64)
            ForEach(l) { d in
                let s = Self.look[d.kg] ?? (20, 6)
                VStack(spacing: 6) {
                    ZStack {
                        Rectangle().fill(pal.hair).frame(height: 3)
                        Capsule().fill(pal.ink).frame(width: s.w, height: s.h)
                    }
                    .frame(width: 32, height: 64)
                    Text(Gym.num(d.kg)).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(pal.faint).fixedSize()
                }
                .transition(.asymmetric(insertion: .offset(x: 60).combined(with: .opacity), removal: .offset(x: 60).combined(with: .opacity)))
            }
            Rectangle().fill(pal.hair).frame(width: 40, height: 3).frame(height: 64)
            Spacer(minLength: 0)
            Text(l.isEmpty ? "Just the bar" : "On each side").face(.small).foregroundStyle(pal.faint).frame(height: 64).padding(.trailing, Look.side)
        }
        .frame(height: 86, alignment: .top)
        .animation(.spring(duration: 0.34, bounce: 0.16), value: l.map(\.id))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(l.isEmpty ? "Just the bar" : "On each side: \(ListFormatter.localizedString(byJoining: l.map { Gym.num($0.kg) }))")
    }
}

// MARK: - the rest

private struct RestHead: View {
    let next: Next
    let rest: Rest
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    /// Minus the seconds that are left, so the ruler runs toward zero.
    @State private var motor = RulerMotor(-120, in: -600...0, step: 5, bigStep: 30)

    var body: some View {
        let l = next.lift
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { t in
            let real = -max(0, rest.until.timeIntervalSince(t.date)), v = motor.moving ? motor.value : real
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(l.name) in").face(.lead, .medium).foregroundStyle(pal.dim).lineLimit(1).minimumScaleFactor(0.6).frame(minHeight: 30, alignment: .bottomLeading).padding(.top, 22)
                    BigCount(seconds: min(600, max(0, -v)).rounded(.up), size: Huge.size).padding(.top, -Huge.size * 0.1).padding(.leading, -Huge.size * 0.045)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(next.w.map { "\(Gym.num($0)) \(l.gear == .hands ? "\(l.unit) in each hand" : l.unit) for \(next.r)." } ?? "\(next.r) \(next.r == 1 ? "rep" : "reps").")
                        Text(next.set < l.sets ? "Set \(next.set + 1) of \(l.sets)." : "One more set.").foregroundStyle(pal.dim)
                    }
                    .face(.body).frame(minHeight: 48, alignment: .topLeading).padding(.top, -4)
                }
                .padding(.horizontal, Look.side)
                TwoSteps(less: "gobackward.15", more: "goforward.15", middle: "Rest") { d in app.setRest(-real + Double(d) * 15) }
                    .accessibilityElement().accessibilityLabel("Rest").accessibilityValue("\(Int(-real)) seconds left")
                    .accessibilityAdjustableAction { d in app.setRest(-real + (d == .increment ? 15 : -15)) }
            }
            .onChange(of: t.date) { if !motor.moving { motor.place(real) } }
        }
        .onAppear { motor.onSettle = { v in app.setRest(-v) } }
    }
}

// MARK: - pieces

/// Less on the left, more on the right.
struct TwoSteps: View {
    let less: String, more: String, middle: String
    let turn: (Int) -> Void
    @Environment(\.pal) private var pal
    var body: some View {
        HStack {
            button(less, -1); Spacer()
            Text(middle).face(.body, .medium).foregroundStyle(pal.dim); Spacer()
            button(more, 1)
        }
        .padding(.horizontal, Look.side).padding(.vertical, 14)
    }
    private func button(_ icon: String, _ d: Int) -> some View {
        Button { Buzz.tap(); turn(d) } label: {
            Image(systemName: icon).font(.system(size: 22, weight: .semibold)).foregroundStyle(pal.ink)
                .frame(width: 88, height: 60).background(pal.ink.opacity(0.13), in: .capsule)
        }
        .buttonStyle(Press()).buttonRepeatBehavior(.enabled)
    }
}

/// The button of the page. Its dash bends into a check, and then it's the next set's turn.
private struct DoneButton: View {
    let ticked: Bool
    let act: () -> Void
    @Environment(\.pal) private var pal
    var body: some View {
        Button(action: act) {
            HStack(spacing: 14) {
                TickMark(done: ticked, size: 24, weight: 4, faint: false)
                Text("Done").face(.lead, .semibold)
            }
            .environment(\.pal, Palette(bg: pal.ink, ink: pal.bg))
            .foregroundStyle(pal.bg).frame(maxWidth: .infinity, minHeight: 72)
            .background(pal.ink, in: .capsule)
        }
        .buttonStyle(Press())
        .accessibilityLabel("Set done")
    }
}

/// The sets of this lift: a dash each, bent into a check when it's done, with the reps you got.
private struct SetMarks: View {
    let next: Next
    let open: (Int) -> Void
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        let s = app.sets(next.lift), n = max(next.lift.sets, s.count, next.set + 1)
        HStack(spacing: 0) {
            ForEach(0..<n, id: \.self) { i in
                let v = s[safe: i] ?? nil
                Button { if v != nil { Buzz.tap(); open(i) } } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        TickMark(done: v != nil, size: 20, weight: 2.8, faint: false).opacity(v != nil || i == next.set ? 1 : 0.4)
                        Text(v.map { Gym.num($0.r) } ?? "\(next.r)").face(.body, v == nil ? .regular : .medium).monospacedDigit().foregroundStyle(v == nil ? pal.faint : pal.ink)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(PressRow()).disabled(v == nil)
                .accessibilityLabel(v.map { "Set \(i + 1), \(Gym.num($0.r)) reps" } ?? "Set \(i + 1), not done")
            }
            if n < 5 { Color.clear.frame(height: 1).frame(maxWidth: .infinity) }
        }
    }
}

/// Another lift of this workout: tap to do it now, hold for more.
private struct LiftRow: View {
    let lift: Lift
    let w: Workout
    let go: () -> Void
    let more: () -> Void
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        let done = app.finished(lift), s = app.sets(lift).compactMap { $0 }, n = app.next(lift, w)
        Button { Buzz.tap(); go() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                TickMark(done: done, size: 18, weight: 2.5).frame(width: 40, height: 18, alignment: .leading).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                Text(lift.name).face(.body).foregroundStyle(done ? pal.faint : pal.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                Text(s.isEmpty ? n.w.map { "\(Gym.num($0)) \(lift.unit)" } ?? "\(n.r) reps" : s.map { Gym.num($0.r) }.joined(separator: ", ")).face(.body).monospacedDigit().foregroundStyle(done ? pal.faint : pal.dim)
            }
            .padding(.vertical, 12).frame(minHeight: 48)
        }
        .buttonStyle(PressRow())
        .contextMenu { Button("How it’s going", action: more) }
        .accessibilityAction(named: "How it’s going", more)
    }
}

/// The whole workout as marks: one for every set, as tall as it was hard for you.
private struct Effort: View {
    let app: TankModel
    let w: Workout
    @Environment(\.pal) private var pal
    var body: some View {
        let groups = w.lifts.compactMap { l -> (name: String, h: [CGFloat], best: Bool)? in
            let s = app.sets(l).compactMap { $0 }
            guard !s.isEmpty else { return nil }
            let top = max(1, app.past(l.id).map { Gym.score($0.top) }.max() ?? 1)
            return (l.name, s.map { CGFloat(max(0.2, min(1, (Gym.score($0) / top - 0.5) * 2))) }, app.finish?.news.contains { $0.id == l.id } ?? false)
        }
        Canvas { ctx, size in
            let total = groups.reduce(0) { $0 + $1.h.count }, gap = min(20, (size.width - 2 * Look.side) / CGFloat(max(1, total + groups.count * 2)))
            var x = Look.side + 1
            for g in groups {
                for h in g.h {
                    ctx.fill(Path(roundedRect: CGRect(x: x - 1.5, y: 60 - 52 * h, width: 3, height: 52 * h), cornerRadius: 1.5), with: .color(pal.ink.opacity(g.best ? 1 : 0.5)))
                    x += gap
                }
                x += gap * 1.6
            }
        }
        .accessibilityHidden(true)
    }
}

/// A set you already did: change it, or take it away.
private struct OneSet: View {
    let lift: Lift
    let i: Int
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let v = app.sets(lift)[safe: i] ?? nil
        VStack(alignment: .leading, spacing: 0) {
            Text("\(lift.name), set \(i + 1)").face(.title).fixedSize(horizontal: false, vertical: true).padding(.bottom, 10)
            if let v {
                RulerField(label: "Reps", value: Int(v.r), range: 0...60, step: 1, big: 5, text: { "\($0)" }) { app.fix(lift, i, SetVal(w: v.w, r: Double($0))) }
                if let w = v.w {
                    // in half kilos, so 12.5 fits
                    RulerField(label: "Weight", value: Int((w * 2).rounded()), range: 2...640, step: lift.gear == .bar ? 5 : 1, big: 10, text: { "\(Gym.num(Double($0) / 2)) \(lift.unit)" }) { app.fix(lift, i, SetVal(w: Double($0) / 2, r: v.r)) }
                }
                Button("Remove this set") { Buzz.tap(); app.fix(lift, i, nil); dismiss() }.face(.body).foregroundStyle(pal.dim).frame(minHeight: 52).padding(.top, 6)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Look.side).padding(.top, 40).frame(maxWidth: .infinity, alignment: .leading)
        .presentationDetents([.height(v?.w == nil ? 260 : 350)])
    }
}
