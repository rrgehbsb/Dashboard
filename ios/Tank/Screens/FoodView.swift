import SwiftUI

/// What's still to eat, on a gauge. Tick a usual food, or turn the gauge for something quick.
struct FoodView: View {
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var day: String?
    @State private var bite: Bite?

    var body: some View {
        let dk = day ?? IL.today, l = app.bites(dk), today = dk == IL.today
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TopLine { Text(IL.longDate(dk)).face(.small, .medium).foregroundStyle(pal.faint) }
                if today, l.isEmpty, app.cooking.isEmpty, app.goal.kcal == nil { Hungry().padding(.horizontal, Look.side) }
                else { Gauge(dk: dk, eaten: app.eaten(dk), goal: app.goal).id(dk) }
                VStack(alignment: .leading, spacing: 32) {
                    if today {
                        usual
                        if l.isEmpty, app.cooking.isEmpty, app.usual(1).isEmpty { Button("Add food") { app.eatOpen = true }.buttonStyle(MainButton()) }
                    }
                    if !l.isEmpty || !app.cooking.isEmpty { list(l, dk) }
                    others(dk)
                }
                .padding(.horizontal, Look.side).padding(.top, 20)
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(pal.ink)
        .refreshable { await app.wake() }
        .sheet(item: $bite) { b in BiteSheet(id: b.id, dk: dk).sheetLook(pal, app) }
        .task {
            guard app.demo, UserDefaults.standard.string(forKey: "sheet") == "bite" else { return }
            try? await Task.sleep(nanoseconds: 900_000_000)
            bite = app.bites(IL.today).last
        }
    }

    /// Your usual food around this time: tick it, and it's in.
    @ViewBuilder private var usual: some View {
        let u = app.usual(3)
        if !u.isEmpty {
            Part(title: "The usual") { ForEach(u) { b in UsualRow(bite: b) { app.eatAgain(b) } } }
        }
    }
    private func list(_ l: [Bite], _ dk: String) -> some View {
        Part(title: dk == IL.today ? "Today" : IL.when(dk)) {
            if dk == IL.today {
                ForEach(app.cooking) { c in
                    HStack { Text(c.text).face(.body).foregroundStyle(pal.dim).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 12); ProgressView().tint(pal.dim) }.frame(minHeight: 48).transition(.opacity)
                }
            }
            ForEach(l.reversed()) { b in
                Button { Buzz.tap(); bite = b } label: { ValueLine(label: b.name, value: b.kcal.map { Int($0).formatted() } ?? "No calories") }.buttonStyle(PressRow())
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
            }
        }
    }
    @ViewBuilder private func others(_ dk: String) -> some View {
        let days = ([IL.today] + app.fedDays).filter { $0 != dk }.prefix(7)
        if days.count > 1 || dk != IL.today {
            Part(title: "Other days") {
                ForEach(days, id: \.self) { d in
                    let e = app.eaten(d)
                    Button { Buzz.tap(); withAnimation(Look.quick) { day = d == IL.today ? nil : d }; app.eatDay = d == IL.today ? nil : d } label: {
                        ValueLine(label: IL.when(d), value: "\(Int(e.kcal).formatted()), \(Int(e.protein)) g")
                    }
                    .buttonStyle(PressRow())
                }
            }
        }
    }
}

/// Nothing yet today, and no goal: one clear thing to do.
private struct Hungry: View {
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What did you eat today?").face(.title).padding(.top, 22).fixedSize(horizontal: false, vertical: true)
            Text("Say it the way you’d say it to a friend: two eggs, toast and a coffee.").face(.body).foregroundStyle(pal.dim).lineSpacing(2).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
            Button("Add food") { app.eatOpen = true }.buttonStyle(MainButton()).padding(.top, 26)
        }
    }
}

/// The tank: what's left is to the right of the hand. Turn it to add a rough amount.
private struct Gauge: View {
    let dk: String
    let eaten: (kcal: Double, protein: Double)
    let goal: Goal
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var motor = RulerMotor(0, in: 0...9000, step: 50, bigStep: 500)
    @State private var turned = false

    var body: some View {
        let k = eaten.kcal, extra = turned ? max(0, ((motor.value - k) / 50).rounded() * 50) : 0
        // while it fills up, the number runs along
        let shown = turned ? k : min(max(motor.value, 0), max(k, motor.value)), left = goal.kcal.map { Double($0) - shown }
        let full = goal.kcal.map { Double($0) - k < 25 } ?? false
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(extra > 0 ? "Add" : dk != IL.today ? "\(IL.when(dk)) you ate" : full ? "The tank is full" : goal.kcal == nil ? "Eaten today" : "Still to eat").face(.title)
                    .contentTransition(.opacity).animation(Look.quick, value: extra > 0).frame(minHeight: 46, alignment: .bottomLeading).padding(.top, 22)
                let n = extra > 0 ? extra : full || goal.kcal == nil || dk != IL.today ? shown : max(0, left ?? 0)
                Huge(text: Int(n.rounded()).formatted(), unit: "kcal", value: full || goal.kcal == nil ? n : -n)
                    .animation(.snappy(duration: 0.18), value: Int(n))
                Text(line(extra, full)).face(.body).foregroundStyle(pal.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true).frame(minHeight: 48, alignment: .topLeading).padding(.top, -4)
            }
            .padding(.horizontal, Look.side)
            face.padding(.top, 10)
            if extra > 0 {
                HStack(spacing: 14) {
                    Button("Add \(Int(extra)) kcal") {
                        app.eat("About \(Int(extra)) kcal", kcal: extra, protein: nil, src: "ruler", on: dk)
                    }
                    .buttonStyle(MainButton())
                    Button { Buzz.tap(); back() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(width: 56, height: 56) }
                        .glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Never mind")
                }
                .padding(.horizontal, Look.side).padding(.top, 10).transition(.opacity)
            }
        }
        .animation(Look.quick, value: extra > 0)
        .onAppear {
            stops(k)
            // the first time you see it today it fills up; after that it just stands there
            if app.shown == dk || app.demo && UserDefaults.standard.bool(forKey: "still") { motor.place(k) } else { app.shown = dk; motor.place(0); motor.glide(to: k) }
        }
        .onChange(of: motor.moving) { _, m in if m, !gliding { turned = true } else if !m { gliding = false; if abs(motor.value - k) < 25 { turned = false } } }
        .onChange(of: k) { _, x in turned = false; gliding = true; stops(x); motor.glide(to: x, clicks: true) }
    }
    @State private var gliding = true

    private func stops(_ k: Double) { motor.range = k...(k + 3000); motor.stops = (0...60).map { k + Double($0) * 50 } }
    private func back() { gliding = true; turned = false; motor.glide(to: eaten.kcal) }

    private func line(_ extra: Double, _ full: Bool) -> String {
        if extra > 0 { return "A rough amount is fine. For the real numbers, press + and say what it was." }
        let p = Int(eaten.protein.rounded()), togo = goal.protein.map { $0 - p }
        if dk != IL.today { return "and \(p) g of protein." }
        guard goal.kcal != nil else { return "and \(p) g of protein." }
        if let togo { return togo > 0 ? full ? "today. \(togo) g of protein still to go." : "and \(togo) g of protein." : full ? "today, with \(p) g of protein." : "The protein is done: \(p) g." }
        return full ? "today, with \(p) g of protein." : "You’ve had \(p) g of protein."
    }

    private var face: some View {
        let top = Double(goal.kcal ?? 2500), per = (UIScreen.main.bounds.width - 2 * Look.side - 8) / CGFloat(top)
        return RulerFace(value: motor.value, perUnit: per, step: 50, range: 0...9000, height: 96, base: 56, handHeight: 48,
                         mark: { u in
                             let big = Int(u) % 500 == 0, over = goal.kcal != nil && u > top
                             return Mark(height: big ? 28 : 13, opacity: over ? 0.16 : big ? 0.8 : 0.4)
                         },
                         label: { u in
                             // what's behind the hand is eaten: no numbers there (they'd be cut by the screen's edge)
                             guard Int(u) % 500 == 0, u > 0, u >= motor.value else { return nil }
                             if goal.kcal != nil, abs(u - top) < 320 || u > top { return nil }
                             return Int(u).formatted()
                         },
                         extra: { ctx, _, x in
                             guard goal.kcal != nil else { return }
                             let p = x(top)
                             ctx.fill(Path(roundedRect: CGRect(x: p - 1.5, y: 56 - 40, width: 3, height: 40), cornerRadius: 1.5), with: .color(pal.ink))
                             ctx.draw(Text(Int(top).formatted()).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(pal.ink), at: CGPoint(x: min(p, UIScreen.main.bounds.width - 30), y: 56 + 18))
                         })
            .rulerDrag(motor, perUnit: per)
            .accessibilityElement().accessibilityLabel("Add a rough amount").accessibilityValue("\(Int(max(0, motor.value - eaten.kcal))) calories")
            .accessibilityAdjustableAction { d in turned = true; motor.glide(to: motor.value + (d == .increment ? 100 : -100)) }
    }
}

private struct UsualRow: View {
    let bite: Bite
    let eat: () -> Void
    @State private var ticked = false
    @Environment(\.pal) private var pal
    var body: some View {
        Button {
            guard !ticked else { return }
            Buzz.firm(); ticked = true
            Task { try? await Task.sleep(nanoseconds: 420_000_000); eat(); ticked = false }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                TickMark(done: ticked, size: 18, weight: 2.5, faint: false).frame(width: 40, height: 18, alignment: .leading).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                Text(bite.name).face(.body).foregroundStyle(pal.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                Text(Int(bite.kcal ?? 0).formatted()).face(.body).monospacedDigit().foregroundStyle(pal.dim)
            }
            .padding(.vertical, 12).frame(minHeight: 48)
        }
        .buttonStyle(PressRow())
        .accessibilityHint("Adds it to today")
    }
}

/// Something you ate: put it right, have it again, or take it away.
private struct BiteSheet: View {
    let id: String
    let dk: String
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        if let b = app.bites(dk).first(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 0) {
                Text(b.name).face(.title).fixedSize(horizontal: false, vertical: true)
                Text("At \(IL.hhmm(b.minute)).").face(.body).foregroundStyle(pal.dim).padding(.top, 6).padding(.bottom, 10)
                RulerField(label: "Calories", value: Int(((b.kcal ?? 0) / 10).rounded()) * 10, range: 0...3000, step: 10, big: 100, text: { $0.formatted() }) { app.fix(b, dk, kcal: Double($0)) }
                RulerField(label: "Protein", value: Int((b.protein ?? 0).rounded()), range: 0...200, step: 1, big: 10, text: { "\($0) g" }) { app.fix(b, dk, protein: Double($0)) }
                HStack(spacing: 28) {
                    Button("Had it again") { dismiss(); app.eatAgain(b) }.face(.body, .medium).frame(minHeight: 52)
                    Button("Delete") { Buzz.tap(); dismiss(); app.delete([b.id], dk) }.face(.body).foregroundStyle(pal.dim).frame(minHeight: 52)
                }
                .padding(.top, 6)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Look.side).padding(.top, 40).frame(maxWidth: .infinity, alignment: .leading)
            .presentationDetents([.height(400), .large])
        }
    }
}
