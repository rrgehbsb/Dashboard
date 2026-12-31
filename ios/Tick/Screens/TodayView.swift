import SwiftUI

/// One sentence, one number, the ruler of your day, and what's left to do.
struct TodayView: View {
    @Binding var spot: Spot
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var motor = RulerMotor(Double(IL.nowMin), in: 0...2790, step: 5, bigStep: 60)
    /// You're looking at another time than now (dragged there); it goes back by itself.
    @State private var away = false
    @State private var backTask: Task<Void, Never>? = nil
    @State private var sheet: Sheet? = nil
    @State private var spun = false
    enum Sheet: Identifiable {
        case trip(TripPlan), todos
        var id: String { switch self { case .trip(let p): "trip" + p.dir; case .todos: "todos" } }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let dk = IL.today, sec = IL.nowSec
            let plan = app.plan(dk), next = app.plan(IL.add(dk, 1))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Head(plan: plan, next: next, sec: sec, away: away, motor: motor, act: act) { sheet = .trip($0) }
                    DayRuler(plan: plan, next: next, motor: motor, now: sec / 60)
                        .padding(.top, 14)
                    TodayList(openAll: { sheet = .todos }, openWeek: { d in app.weekFocus = d; spot = .week })
                        .padding(.top, 14)
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: sec) { if !away && !motor.moving { motor.place(sec / 60) } }
        }
        .refreshable { await app.wake() }
        .onChange(of: motor.moving) { _, moving in
            backTask?.cancel()
            if moving { if spun { away = true } } else if away { goBackSoon() }
        }
        .sheet(item: $sheet) { s in
            Group {
                switch s {
                case .trip(let p): TripSheet(plan: p)
                case .todos: TodosSheet()
                }
            }
            .sheetLook(pal, app)
        }
        .sheet(isPresented: Bindable(app).youOpen) { YouView().sheetLook(pal, app) }
        .task { await opening() }
    }

    private func act(_ a: Moment.Act, _ plan: DayPlan) {
        Buzz.done()
        withAnimation(Look.spring) {
            switch a {
            case .ride(let id):
                let k = plan.dk + "|ride-" + id
                app.doneBlocks.insert(k)
                if let tp = plan.blocks.first(where: { $0.id == id })?.trip { RideWatch.shared.tapped(tp) }
                app.offerUndo("You’re on the way") { app.doneBlocks.remove(k); RideWatch.shared.untap(); app.refreshTrips() }
                app.refreshTrips()
            case .done(let id): if let b = plan.blocks.first(where: { $0.id == id }) { app.markDone(b, dk: plan.dk) }
            case .todo(let i): if let t = app.todos(plan.dk).first(where: { $0.index == i }) { app.toggle(t) }
            case .none: break
            }
        }
    }

    // MARK: the ruler goes back to now by itself

    private func goBackSoon() {
        backTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            spun = false
            motor.glide(to: IL.nowSec / 60)
            try? await Task.sleep(nanoseconds: 420_000_000)
            withAnimation(.easeOut(duration: 0.15)) { away = false }
            spun = true
        }
    }

    /// When the app opens, the dial spins to where you are in the day.
    private func opening() async {
        if app.demo, let s = UserDefaults.standard.object(forKey: "scrub") as? String, let m = Double(s) {
            // for testing: -scrub 980 shows the ruler dragged to 16:20
            motor.place(m); away = true; spun = true
        } else if !spun {
            let to = IL.nowSec / 60
            motor.place(max(0, to - 190))
            motor.glide(to: to, clicks: true)
            try? await Task.sleep(nanoseconds: 900_000_000)
            spun = true
        }
        // for testing: -sheet trip|todos
        guard app.demo, let s = UserDefaults.standard.string(forKey: "sheet") else { return }
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        if s == "trip", let t = app.currentTrip ?? app.morning(IL.add(IL.today, 1)) { sheet = .trip(t) }
        if s == "todos" { sheet = .todos }
    }
}

/// The words above the ruler. Only this redraws while you drag.
private struct Head: View {
    let plan: DayPlan, next: DayPlan
    let sec: Double
    let away: Bool
    let motor: RulerMotor
    let act: (Moment.Act, DayPlan) -> Void
    let openTrip: (TripPlan) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    /// The number fills the width of the phone.
    private var big: CGFloat { min(150, (UIScreen.main.bounds.width - 2 * Look.side) / 2.66) }

    var body: some View {
        // the ruler runs on into tomorrow
        let ahead = away && motor.value >= 1440
        let p = ahead ? next : plan
        let m = ahead ? Moments.at(app, next, Int(motor.value) - 1440) : away ? Moments.at(app, plan, Int(motor.value)) : Moments.now(app, plan, sec: sec)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(ahead ? "Tomorrow, " + IL.longDate(p.dk) : IL.longDate(p.dk)).face(.small, .medium).foregroundStyle(pal.faint)
                Spacer()
                Button { app.youOpen = true } label: {
                    Text(String(app.name.prefix(1)).uppercased()).face(.small, .semibold).foregroundStyle(pal.ink).frame(width: 40, height: 40)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("You: settings")
            }
            .padding(.top, 6)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(m.lead).face(.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let b = m.button, !away {
                    Button { act(m.act, p) } label: { Text(b).face(.body, .semibold).foregroundStyle(pal.ink).padding(.horizontal, 18).frame(height: 44) }
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .fixedSize()
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .frame(minHeight: 46, alignment: .bottomLeading)
            .padding(.top, 22)
            .animation(Look.quick, value: m.button)
            Group {
                if let c = m.count { BigCount(seconds: c, size: big) }
                else { Text(IL.hhmm(m.clock ?? 0)).face(.number(big)).contentTransition(away ? .identity : .numericText()) }
            }
            .padding(.top, -big * 0.1).padding(.leading, -big * 0.045)
            line(m, p).padding(.top, -4)
        }
        .foregroundStyle(pal.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Look.side)
    }

    @ViewBuilder private func line(_ m: Moment, _ p: DayPlan) -> some View {
        let text = Text(m.line).face(.body).foregroundStyle(m.warn ? pal.ink : pal.dim)
            .multilineTextAlignment(.leading).lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: 44, alignment: .topLeading)
        if let d = m.trip, let tp = d == "to" ? p.morning : p.afternoon {
            Button { openTrip(tp) } label: { text }.buttonStyle(PressRow()).accessibilityHint("Opens the trip")
        } else { text }
    }
}

/// Your day drawn as marks: tall where something's on, short where you're free.
struct DayRuler: View {
    let plan: DayPlan
    var next: DayPlan? = nil      // tomorrow, joined on at midnight
    let motor: RulerMotor
    let now: Double
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    private let per: CGFloat = 1.6 // points per minute

    var body: some View {
        let shape = app.cached("shape" + plan.dk + (next == nil ? "" : "+")) { DayShape(app, plan, next) }
        RulerFace(value: motor.value, perUnit: per, step: 5, range: 0...(next == nil ? 1560 : 2880), height: 128, base: 84, handHeight: 64,
                  mark: { u in
                      var k = shape.mark(Int(u))
                      if u < now - 2.5 { k.opacity *= 0.4 }
                      return k
                  },
                  label: { u in Int(u) % 60 == 0 ? "\((Int(u) / 60) % 24):00" : nil },
                  extra: { ctx, size, x in names(&ctx, size, x, shape) })
            .rulerDrag(motor, perUnit: per)
            .onAppear { motor.edges = shape.starts }
            .onChange(of: shape.starts) { _, s in motor.edges = s }
            .accessibilityElement()
            .accessibilityLabel("Your day")
            .accessibilityValue(Moments.at(app, plan, Int(motor.value)).lead + " at " + IL.hhmm(Int(motor.value)))
            .accessibilityAdjustableAction { d in motor.glide(to: motor.value + (d == .increment ? 30 : -30)) }
    }

    /// What's coming, written above its first mark. It fades as it reaches the hand
    /// (the big sentence takes over from there).
    private func names(_ ctx: inout GraphicsContext, _ size: CGSize, _ x: (Double) -> CGFloat, _ shape: DayShape) {
        var free: CGFloat = -100
        for b in shape.blocks where b.kind != .wake {
            let px = x(Double(b.start))
            guard px < size.width + 40, px > Look.side - 40, px >= free else { continue }
            let t = ctx.resolve(Text(b.name).font(.system(size: 15, weight: .medium)).foregroundStyle(pal.ink))
            let near = min(1, max(0, (px - Look.side - 6) / 26))
            var c = ctx
            c.opacity = near * (Double(b.start) < now ? 0.4 : 0.92)
            // above whatever stands under the words, not just above its own marks
            let w = t.measure(in: CGSize(width: 400, height: 30)).width
            let tall = stride(from: b.start / 5 * 5, through: b.start + Int(w / per), by: 5).map { shape.level($0).height }.max() ?? 0
            c.draw(t, at: CGPoint(x: px - 1, y: 84 - max(tall, shape.height(b)) - 16), anchor: .leading)
            if near > 0.2 { free = px + w + 14 }
        }
    }
}

/// The skyline of a day (used by the ruler, the Week page and the widgets).
struct DayShape {
    struct Block { let kind: DayPlan.Kind, start: Int, end: Int, name: String }
    private(set) var blocks: [Block] = []
    private var lessons: [(Int, Int)] = []
    var starts: [Double] { blocks.filter { $0.kind != .wake }.map { Double($0.start) } }

    @MainActor init(_ app: AppModel, _ plan: DayPlan, _ next: DayPlan? = nil) {
        for (p, off) in [(plan, 0)] + (next.map { [($0, 1440)] } ?? []) {
            blocks += p.blocks.filter { off == 0 || $0.kind != .sleep }.map { Block(kind: $0.kind, start: $0.start + off, end: $0.end + off, name: $0.name) }
            if p.times != nil { lessons += Moments.lessons(app, p.dk).map { ($0.start + off, $0.end + off) } }
        }
    }
    func level(_ b: Block) -> Level {
        switch b.kind { case .school: .school; case .routine: .routine; case .study: .study; case .task: .task; case .tripTo, .tripHome: .trip; case .sleep, .wake: .sleep }
    }
    func level(_ m: Int) -> Level {
        guard let b = blocks.filter({ $0.kind != .wake && $0.kind != .sleep && $0.start - 2 <= m && m < $0.end - 2 }).min(by: { ($0.end - $0.start) < ($1.end - $1.start) }) else {
            return m % 60 == 0 ? .hour : .free
        }
        if b.kind == .school, !lessons.isEmpty, !lessons.contains(where: { $0.0 - 2 <= m && m < $0.1 - 2 }) { return .rest } // a break
        return level(b)
    }
    func height(_ b: Block) -> CGFloat { level(b).height }
    func mark(_ m: Int) -> Mark { let l = level(m); return Mark(height: l.height, opacity: l.opacity) }
}
