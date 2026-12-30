import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var sheet: Sheet? = nil
    @State private var tickID: UUID? = nil

    enum Sheet: Identifiable {
        case bus(TripPlan), day, todos, settings, setup
        var id: String {
            switch self {
            case .bus(let p): return "bus-" + p.dir
            case .day: return "day"
            case .todos: return "todos"
            case .settings: return "settings"
            case .setup: return "setup"
            }
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let dk = IL.today
            let plan = app.plan(dk)
            let nowSec = IL.nowSec
            let cur = plan.current(now: Int(nowSec / 60), done: app.doneBlocks)
            GeometryReader { geo in
                // like the design: 54 pt on a 390 pt wide phone, a little smaller on narrower ones
                let big = min(54, min(geo.size.width, 640) * 0.128)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header(dk)
                        DayStrip(plan: plan, current: cur, nowMin: nowSec / 60)
                            .padding(.top, 12)
                        hero(plan: plan, block: cur, nowSec: nowSec, size: big)
                            .frame(minHeight: 224, alignment: .top)
                            .padding(.top, 22)
                        TodoSection(sheet: $sheet)
                            .padding(.top, 10)
                        Spacer(minLength: 24)
                        footer(plan: plan, block: cur)
                            .padding(.bottom, 14)
                    }
                    .padding(.horizontal, 24)
                    .frame(maxWidth: 640, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geo.size.height, alignment: .top)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .overlay(alignment: .top) {
                if let id = tickID { BigTick().id(id).padding(.top, 110) }
            }
        }
        .sheet(item: $sheet) { s in
            Group {
                switch s {
                case .bus(let p): BusSheet(plan: p)
                case .day: DaySheet()
                case .todos: TodosSheet()
                case .settings: SettingsView()
                case .setup: SettingsView(startWithSetup: true)
                }
            }
            .environment(app)
            .environment(\.pal, pal)
            .tickSheet(pal)
        }
        .refreshable { await app.wake() }
        .task {
            // for testing: launch with -sheet day|todos|settings|bus
            guard app.demo, let s = UserDefaults.standard.string(forKey: "sheet") else { return }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            switch s {
            case "day": sheet = .day
            case "todos": sheet = .todos
            case "settings": app.youOpen = true
            case "bus": if let m = app.currentTrip { sheet = .bus(m) }
            default: break
            }
        }
    }

    // MARK: header

    private func header(_ dk: String) -> some View {
        HStack {
            Text(IL.longDate(dk)).font(.geist(15)).foregroundStyle(pal.sub)
            Spacer()
            YouButton()
        }
        .padding(.top, 8)
    }

    // MARK: the big sentence

    struct Hero {
        var big: String
        var small: String = ""
        var arrive: (String, String, Bool)? = nil  // "At school 08:24", "6 min early", warning?
        var button: String? = nil
        var changeBus: TripPlan? = nil
        var action: (() -> Void)? = nil
    }

    @ViewBuilder
    private func hero(plan: DayPlan, block: DayPlan.Block?, nowSec: Double, size: CGFloat) -> some View {
        let h = heroModel(plan: plan, block: block, nowSec: nowSec)
        VStack(alignment: .leading, spacing: 0) {
            BigSentence(text: h.big, size: size, color: UIColor(pal.ink))
            if !h.small.isEmpty {
                Text(h.small).font(.geist(16)).foregroundStyle(pal.sub)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }
            if let a = h.arrive {
                (Text(a.0 + " ").font(.geist(16, .semibold)).foregroundStyle(pal.ink)
                 + Text("· " + a.1).font(.geist(16)).foregroundStyle(a.2 ? Color(hex: 0xFF7A4D) : pal.sub))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            HStack(spacing: 18) {
                if let b = h.button, let act = h.action {
                    BigLinkButton(title: b) {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { act() }
                        tickID = UUID()
                    }
                }
                if let p = h.changeBus { SmallLink(title: p.dir == "to" ? "Change bus" : "Change train") { sheet = .bus(p) } }
            }
            .padding(.top, 6)
            if !app.isSetUp && !app.demo {
                Button { app.setupOpen = true } label: {
                    Text("Set up your class and bus stop →").font(.geist(16, .semibold)).foregroundStyle(Palette.accent)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: block?.id)
    }

    private func heroModel(plan: DayPlan, block: DayPlan.Block?, nowSec: Double) -> Hero {
        let dk = plan.dk
        let now = Int(nowSec / 60)
        guard let b = block else {
            if let tm = app.morning(IL.add(dk, 1)) {
                let w = tm.pick
                return Hero(big: "All done for today.", small: "Tomorrow: leave at \(IL.hhmm(w.leave))" + (w.bus.map { ", bus \($0.line)" } ?? "") + ".")
            }
            return Hero(big: "All done for today.", small: "Nothing early tomorrow.")
        }
        // a long gap before the next thing: say you're free
        if b.trip == nil, b.start - now > 75, b.kind != .school {
            if let h = plan.holiday, plan.times == nil {
                return Hero(big: "No school today.", small: h)
            }
            if b.kind == .sleep {
                let next = nextSchoolDay(after: dk)
                return Hero(big: plan.times == nil ? "Free day." : "Free time.", small: next ?? "Nothing planned. Add something below.")
            }
            return Hero(big: "Free till \(IL.hhmm(b.start)).", small: "Then \(lowFirst(b.name))" + (b.note.isEmpty ? "." : " · \(b.note)."))
        }
        switch b.kind {
        case .tripTo, .tripHome:
            guard let tp = b.trip else { return Hero(big: b.name) }
            let w = tp.pick, to = tp.dir == "to"
            let riding = app.doneBlocks.contains(dk + "|ride-" + b.id) || now >= w.leave
            let secs = Double(w.leave * 60) - nowSec
            if !riding {
                let countdown = secs <= Double((to ? 90 : 45) * 60)
                let big = countdown ? "Leave in \(IL.clock(secs))." : (to ? "Leave at \(IL.hhmm(w.leave))." : "Leave school \(IL.hhmm(w.leave)).")
                var small: String
                if to {
                    small = w.bus.map { "Bus \($0.line) at \(IL.hhmm($0.at)) · train \(IL.hhmm(w.train.dep))" } ?? "Train \(IL.hhmm(w.train.dep)) from Rosh HaAyin North"
                    if let bus = w.bus, let stop = app.commute.stop, let live = app.transit.liveBus(stop: stop, trip: bus, dk: dk), live.tracked {
                        small += live.delay >= 2 ? " · bus running \(live.delay) min late" : " · bus on time"
                    }
                } else {
                    small = "Train \(IL.hhmm(w.train.dep))" + (w.bus.map { ", then bus \($0.line) at \(IL.hhmm($0.at))" } ?? "")
                }
                var arrive: (String, String, Bool)
                if to {
                    let diff = w.arrive - tp.times.start
                    let note = diff < 0 ? "\(-diff) min early" : diff == 0 ? "right on time" : diff <= tp.times.lateOK ? "\(diff) min late, that’s ok" : "\(diff) min late"
                    arrive = ("At school \(IL.hhmm(w.arrive))", note, diff > tp.times.lateOK)
                } else {
                    arrive = ("Home \(IL.hhmm(w.arrive))", tp.times.end < w.leave - 20 ? "school ends \(IL.hhmm(tp.times.end))" : "after school", false)
                }
                return Hero(big: big, small: small, arrive: arrive, button: to ? "On the bus" : "On my way", changeBus: tp) {
                    app.doneBlocks.insert(dk + "|ride-" + b.id)
                    app.offerUndo("On the way") { app.doneBlocks.remove(dk + "|ride-" + b.id) }
                    app.refreshTrips()
                }
            }
            if to {
                let hz = w.hzKind == "foot" ? "then a \(Transit.hzWalk) min walk" : "then bus \(w.hzBus?.line ?? "") (\(w.hzNick))"
                let busStill = w.bus.map { $0.at > now } ?? false
                let small = busStill ? "Bus \(w.bus!.line) at \(IL.hhmm(w.bus!.at)), train \(IL.hhmm(w.train.dep))" : "Train \(IL.hhmm(w.train.dep)), \(hz)"
                return Hero(big: "School at \(IL.hhmm(w.arrive)).", small: small, button: "I’m there", changeBus: busStill ? tp : nil) { app.markDone(b, dk: dk) }
            }
            let small = "Train \(IL.hhmm(w.train.dep))" + (w.bus.map { " · bus \($0.line) at \(IL.hhmm($0.at))" } ?? "")
            return Hero(big: "Home by \(IL.hhmm(w.arrive)).", small: small, button: "I’m home") { app.markDone(b, dk: dk) }

        case .school:
            let s = app.schoolSettings
            let v = app.school.lessons(dk, s)
            let real = v.periods.filter { !$0.items.isEmpty && $0.status != "cancelled" }
            if now < b.start {
                let first = real.first.flatMap { $0.items.first }.map { Subjects.name($0.subject) }
                return Hero(big: "School at \(IL.hhmm(b.start)).", small: first.map { "First: \($0)" } ?? "", button: nil)
            }
            var small = ""
            if let nowP = real.first(where: { (IL.tm($0.start) ?? 0) <= now && now < (IL.tm($0.end) ?? 0) }) {
                small = "Now: " + nowP.items.map { Subjects.name($0.subject) }.joined(separator: " / ")
                if let next = real.first(where: { (IL.tm($0.start) ?? 0) > now }) {
                    small += " · then " + next.items.map { Subjects.name($0.subject) }.joined(separator: " / ")
                }
            } else if let next = real.first(where: { (IL.tm($0.start) ?? 0) > now }) {
                small = "Break. Next: " + next.items.map { Subjects.name($0.subject) }.joined(separator: " / ") + " at \(next.start ?? "")"
            }
            let changed = v.periods.filter { ["changed", "cancelled", "added"].contains($0.status) }
            if !changed.isEmpty { small += (small.isEmpty ? "" : "\n") + "\(changed.count) \(changed.count == 1 ? "change" : "changes") today" }
            return Hero(big: "School till \(IL.hhmm(b.end)).", small: small, button: "Done") { app.markDone(b, dk: dk) }

        case .study:
            let running = now >= b.start
            return Hero(big: running ? "\(b.name) till \(IL.hhmm(b.end))." : "\(b.name) at \(IL.hhmm(b.start)).",
                        small: b.note.prefix(1).uppercased() + b.note.dropFirst() + (app.studyFirst ? ". Hobbies after." : "."), button: "Done") { app.markDone(b, dk: dk) }
        case .routine:
            let running = now >= b.start
            return Hero(big: running ? "\(b.name) till \(IL.hhmm(b.end))." : "\(b.name) at \(IL.hhmm(b.start)).", small: "", button: running ? "Done" : nil) { app.markDone(b, dk: dk) }
        case .task:
            let todo = app.todos(dk).first { "task-\($0.index)" == b.id }
            return Hero(big: now >= b.start ? "\(b.name)." : "\(b.name) at \(IL.hhmm(b.start)).", small: "", button: "Done") {
                if let todo { app.toggle(todo) } else { app.markDone(b, dk: dk) }
            }
        case .sleep:
            return Hero(big: now >= b.start ? "Time to sleep." : "Sleep at \(IL.hhmm(b.start)).", small: b.note.prefix(1).uppercased() + b.note.dropFirst() + ".")
        case .wake:
            return Hero(big: b.name)
        }
    }

    private func nextSchoolDay(after dk: String) -> String? {
        for i in 1...4 {
            let d = IL.add(dk, i)
            if let m = app.morning(d) {
                let w = m.pick
                return "\(IL.when(d)): leave at \(IL.hhmm(w.leave))" + (w.bus.map { ", bus \($0.line)" } ?? "") + "."
            }
        }
        return nil
    }

    // MARK: footer

    @ViewBuilder
    private func footer(plan: DayPlan, block: DayPlan.Block?) -> some View {
        let next = app.schoolItems(days: 10).filter { !$0.done }
        let items = next.filter { IL.daysFrom($0.dk) <= 1 } + app.lateHomework() + next.filter { IL.daysFrom($0.dk) > 1 }
        let rest = plan.rest(after: block, done: app.doneBlocks)
        VStack(alignment: .leading, spacing: 8) {
            if let first = items.first {
                Button { app.weekFocus = first.dk; NotificationCenter.default.post(name: .tickShowWeek, object: nil) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tests and homework").font(.geist(13)).foregroundStyle(pal.faint)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(first.kind == "test" ? Palette.accent : pal.sub).frame(width: 7, height: 7).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                            Text(testsLine(first, more: items.count - 1, plan: plan))
                                .font(.geist(15)).foregroundStyle(pal.ink)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button { sheet = .day } label: {
                HStack(alignment: .bottom, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Rest of today").font(.geist(13)).foregroundStyle(pal.faint)
                        Text(rest.isEmpty ? "Nothing else today" : rest.prefix(2).map { "\($0.name) \(IL.hhmm($0.start))" }.joined(separator: " · ") + (rest.count > 2 ? " · \(rest.count - 2) more" : ""))
                            .font(.geist(15)).foregroundStyle(pal.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(pal.faint).padding(.bottom, 3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// "Math test Thursday · 2 h of study tonight · 1 more"
    private func testsLine(_ first: AppModel.SchoolItem, more: Int, plan: DayPlan) -> String {
        var s = first.title + (first.kind == "test" ? " " : first.dk < IL.today ? " · was due " : " · ") + IL.whenMid(first.dk)
        if first.kind == "test", IL.daysFrom(first.dk) >= 1, let b = plan.blocks.first(where: { $0.kind == .study && $0.id == "study-\(first.id)" }), b.end > IL.nowMin, !app.doneBlocks.contains(plan.dk + "|" + b.id) {
            let m = b.end - b.start
            s += " · " + (m % 60 == 0 ? "\(m / 60) h" : m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min") + " of study " + (b.start >= 18 * 60 ? "tonight" : "today")
        }
        if more > 0 { s += " · \(more) more" }
        return s
    }
}

/// "Then volleyball practice", but "Then FRC" (names in capitals stay as they are).
func lowFirst(_ s: String) -> String {
    guard let f = s.first, s.count > 1 else { return s }
    let second = s[s.index(after: s.startIndex)]
    return second.isUppercase ? s : f.lowercased() + s.dropFirst()
}

extension Notification.Name {
    /// The tests line on Today opens the Week tab.
    static let tickShowWeek = Notification.Name("tickShowWeek")
}

/// The thin line of the day, 06:00 → 23:00: done parts white, now orange, later grey.
struct DayStrip: View {
    let plan: DayPlan
    let current: DayPlan.Block?
    let nowMin: Double
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        GeometryReader { g in
            let W = g.size.width
            let x = { (m: Double) in max(0, min(W, (m - 360) / 1020 * W)) }
            let curIdx = current.flatMap { c in plan.blocks.firstIndex { $0.id == c.id } } ?? plan.blocks.count
            ZStack(alignment: .leading) {
                Capsule().fill(pal.track).frame(height: 6)
                ForEach(Array(plan.blocks.enumerated()), id: \.element.id) { i, b in
                    if b.kind != .wake {
                        let l = x(Double(b.start)), r = x(Double(b.end))
                        Capsule().fill(i < curIdx ? pal.ink : i == curIdx ? Palette.accent : pal.future)
                            .frame(width: max(4, r - l), height: 6)
                            .offset(x: l)
                    }
                }
                Rectangle().fill(pal.ink).frame(width: 2, height: 16).offset(x: x(nowMin) - 1)
            }
            .frame(height: 16)
        }
        .frame(height: 16)
        .accessibilityElement()
        .accessibilityLabel("Your day from 6 in the morning to 11 at night")
    }
}
