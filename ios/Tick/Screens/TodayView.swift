import SwiftUI

/// Your day in one look: how long you have, what's coming, what's left to do.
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
    @State private var pulse = 0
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
                    Head(plan: plan, next: next, sec: sec, away: away, motor: motor, act: act)
                    Ahead(plan: plan, sec: sec) { sheet = .trip($0) }.padding(.top, 26)
                    Text("To do").face(.lead, .semibold).foregroundStyle(pal.ink)
                        .padding(.horizontal, Look.side).padding(.top, 26).padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                    TodayList(openAll: { sheet = .todos }, openWeek: { d in app.weekFocus = d; spot = .week })
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: sec) { if !away && !motor.moving { motor.place(sec / 60) } }
        }
        .onChange(of: app.lastDone) { _, d in if d != nil { pulse += 1 } }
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
        Buzz.done(); pulse += 1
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

    // MARK: drag the number to look at another time; it comes back to now by itself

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

        private func opening() async {
        if app.demo, let s = UserDefaults.standard.object(forKey: "scrub") as? String, let m = Double(s) {
            // for testing: -scrub 980 shows the ruler dragged to 16:20
            motor.place(m); away = true; spun = true
        } else if !spun {
            motor.place(IL.nowSec / 60)
            spun = true
        }
        // for testing: -sheet trip|todos
        guard app.demo, let s = UserDefaults.standard.string(forKey: "sheet") else { return }
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        if s == "trip", let t = app.currentTrip ?? app.morning(IL.add(IL.today, 1)) { sheet = .trip(t) }
        if s == "todos" { sheet = .todos }
    }
}

/// The one thing to know now: a few words, a big number, one button.
/// Drag the number sideways to look at another time.
private struct Head: View {
    let plan: DayPlan, next: DayPlan
    let sec: Double
    let away: Bool
    let motor: RulerMotor
    let act: (Moment.Act, DayPlan) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal

    var body: some View {
        // dragging runs on into tomorrow
        let ahead = away && motor.value >= 1440
        let p = ahead ? next : plan
        let m = ahead ? Moments.at(app, next, Int(motor.value) - 1440) : away ? Moments.at(app, plan, Int(motor.value)) : Moments.now(app, plan, sec: sec)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(ahead ? "Tomorrow" : IL.dayLong[IL.weekday(p.dk)]).face(.lead, .semibold)
                Spacer()
                Button { app.youOpen = true } label: {
                    Text(String(app.name.prefix(1)).uppercased()).face(.body, .semibold).foregroundStyle(pal.ink)
                        .frame(width: 44, height: 44).background(pal.ink.opacity(0.13), in: .circle)
                }
                .accessibilityLabel("You: settings")
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(m.lead).face(.lead, .medium).foregroundStyle(pal.dim).fixedSize(horizontal: false, vertical: true)
                Group {
                    if let c = m.count { BigCount(seconds: c, size: 108) }
                    else { Text(IL.hhmm(m.clock ?? 0)).face(.number(108)).contentTransition(away ? .identity : .numericText()) }
                }
                .fontWeight(.semibold)
                .padding(.leading, -5).padding(.vertical, -6)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            .rulerDrag(motor, perUnit: 1.6)
            .padding(.top, 22)
            // on a trip the rows below say it already
            if m.trip == nil || m.warn || away, !m.line.isEmpty {
                Text(m.line).face(.body, .medium).foregroundStyle(m.warn ? pal.ink : pal.dim).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let b = m.button, !away {
                Button(b) { act(m.act, p) }.buttonStyle(MainButton()).padding(.top, 18)
            }
        }
        .foregroundStyle(pal.ink)
        .padding(.horizontal, Look.side)
        .animation(Look.quick, value: m.button)
    }
}

/// What's coming: a round picture, what it is, when. On the way it's the trip, step by step.
private struct Ahead: View {
    let plan: DayPlan
    let sec: Double
    let openTrip: (TripPlan) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    struct Line: Identifiable { let id: String, icon: String, name: String, note: String, at: Int; var trip: TripPlan? = nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(lines) { r in
                Button { if let t = r.trip { openTrip(t) } } label: { row(r) }
                    .buttonStyle(PressRow()).allowsHitTesting(r.trip != nil)
            }
        }
        .padding(.horizontal, Look.side)
    }

    private func row(_ r: Line) -> some View {
        HStack(spacing: 14) {
            Image(systemName: r.icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(pal.ink)
                .frame(width: 46, height: 46).background(pal.ink.opacity(0.13), in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(r.name).face(.body, .semibold).fixedSize(horizontal: false, vertical: true)
                if !r.note.isEmpty { Text(r.note).face(.small).foregroundStyle(pal.dim) }
            }
            Spacer(minLength: 8)
            Text(IL.hhmm(r.at)).face(.lead, .semibold).monospacedDigit()
        }
        .foregroundStyle(pal.ink).multilineTextAlignment(.leading)
        .frame(minHeight: 62)
        .accessibilityElement(children: .combine)
    }

    private var lines: [Line] {
        let now = sec / 60, m = Moments.now(app, plan, sec: sec)
        if let d = m.trip, let tp = d == "to" ? plan.morning : plan.afternoon {
            let legs = tp.pick.legs(tp.dir, walk: app.commute.walk1).filter { $0.kind != .walk && Double($0.end) > now }
            return legs.map { l in Line(id: "leg\(l.id)", icon: l.kind == .train ? "tram.fill" : "bus.fill", name: l.name, note: "Off at " + IL.hhmm(l.end), at: l.at, trip: tp) }
                + [Line(id: "end", icon: d == "to" ? "book.fill" : "house.fill", name: d == "to" ? "At school" : "Home", note: "", at: tp.pick.arrive, trip: tp)]
        }
        return plan.blocks.filter { $0.kind != .wake && $0.kind != .sleep && Double($0.start) > now }.prefix(3).map { b in
            Line(id: b.id, icon: icon(b.kind), name: b.name, note: IL.span(b.end - b.start), at: b.start, trip: b.trip)
        }
    }
    private func icon(_ k: DayPlan.Kind) -> String {
        switch k {
        case .school: "book.fill"
        case .study: "pencil"
        case .task: "checkmark"
        case .routine: "star.fill"
        case .tripTo, .tripHome: "bus.fill"
        case .sleep, .wake: "moon.fill"
        }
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
