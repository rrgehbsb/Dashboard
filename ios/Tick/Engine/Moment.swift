import Foundation

/// What Tick says about one moment: a few words, one number, one line under it.
/// `now` is the live one (counting down); `at` is any other time you drag the ruler to.
struct Moment: Equatable {
    var lead: String             // "Leave in"
    var count: Double? = nil     // seconds left (ticks)…
    var clock: Int? = nil        // …or a time of day, in minutes
    var line = ""                // "Bus 72 at 07:02. At school 07:51."
    var warn = false             // the line is bad news (too late)
    var button: String? = nil    // "I'm on the bus"
    var act: Act = .none
    var trip: String? = nil      // "to" | "home": the line opens that trip

    enum Act: Equatable { case none, ride(String), done(String), todo(Int) }
}

/// One step of a trip.
struct Leg: Identifiable, Equatable {
    enum Kind { case walk, bus, train, school, home }
    var id: Int { at * 10 + (kind == .walk ? 0 : kind == .bus ? 1 : 2) }
    let at: Int
    let end: Int
    let kind: Kind
    let name: String
}

extension Way {
    /// The trip step by step, from real departures.
    func legs(_ dir: String, walk: Int) -> [Leg] {
        var l: [Leg] = []
        if dir == "to" {
            if let b = bus {
                l.append(Leg(at: leave, end: b.at, kind: .walk, name: "Walk to the stop"))
                l.append(Leg(at: b.at, end: b.off, kind: .bus, name: "Bus \(b.line)"))
            } else { l.append(Leg(at: leave, end: train.dep, kind: .walk, name: "Get to the station")) }
            l.append(Leg(at: train.dep, end: train.arr, kind: .train, name: "Train to Herzliya"))
            if let h = hzBus {
                l.append(Leg(at: h.at, end: h.off, kind: .bus, name: "Bus \(h.line)"))
                l.append(Leg(at: h.off, end: arrive, kind: .walk, name: "Walk to school"))
            } else { l.append(Leg(at: train.arr, end: arrive, kind: .walk, name: "Walk to school")) }
        } else {
            if let h = hzBus {
                l.append(Leg(at: leave, end: h.at, kind: .walk, name: "Walk to the stop"))
                l.append(Leg(at: h.at, end: h.off, kind: .bus, name: "Bus \(h.line)"))
            } else { l.append(Leg(at: leave, end: train.dep, kind: .walk, name: "Walk to the station")) }
            l.append(Leg(at: train.dep, end: train.arr, kind: .train, name: "Train home"))
            if let b = bus {
                l.append(Leg(at: b.at, end: b.off, kind: .bus, name: "Bus \(b.line)"))
                l.append(Leg(at: b.off, end: arrive, kind: .walk, name: "Walk home"))
            } else { l.append(Leg(at: train.arr, end: arrive, kind: .walk, name: "Get home")) }
        }
        return l
    }
}

@MainActor
enum Moments {
    // MARK: right now

    static func now(_ app: AppModel, _ plan: DayPlan, sec: Double) -> Moment {
        let dk = plan.dk, now = Int(sec / 60)
        let left = { (m: Int) -> Double in Double(m * 60) - sec }
        guard let b = plan.current(now: now, done: app.doneBlocks) else { return tomorrow(app, dk) }

        // a long gap before the next thing: you're free
        if b.trip == nil, b.kind != .school, b.start - now > 75 {
            var m = Moment(lead: "Free till", clock: b.start, line: "Then \(lowFirst(b.name))\(length(b)).")
            if b.kind == .sleep { m.line = nextTrip(app, after: dk).map { "Then sleep. \($0)" } ?? "Nothing planned." }
            if plan.times == nil, let h = plan.holiday, now < 12 * 60 { m.line = "\(holiday(h)), no school." }
            return m
        }

        switch b.kind {
        case .tripTo, .tripHome: return trip(app, b, dk, sec)
        case .school: return school(app, plan, b, sec)
        case .study:
            let why = b.note.components(separatedBy: " · ").last.map { cap($0) + "." } ?? ""
            if now >= b.start { return Moment(lead: b.name, count: left(b.end), line: why, button: "Done", act: .done(b.id)) }
            return Moment(lead: "\(b.name) in", count: left(b.start), line: "For \(IL.span(b.end - b.start)). \(why)", button: "Done", act: .done(b.id))
        case .routine:
            if now >= b.start { return Moment(lead: "\(b.name) till", clock: b.end, line: after(plan, b)) }
            return Moment(lead: "\(b.name) in", count: left(b.start), line: "Till \(IL.hhmm(b.end)).")
        case .task:
            let i = Int(b.id.dropFirst(5)) ?? -1
            if now >= b.start { return Moment(lead: b.name, clock: b.start, line: after(plan, b), button: "Done", act: .todo(i)) }
            return Moment(lead: "\(b.name) in", count: left(b.start), line: "At \(IL.hhmm(b.start)).", button: "Done", act: .todo(i))
        case .sleep:
            let next = nextTrip(app, after: dk) ?? "Nothing early tomorrow."
            if now >= b.start {
                if let w = app.morning(IL.add(dk, 1))?.pick { return Moment(lead: "Sleep. Leave at", clock: w.leave, line: busLine(w)) }
                return Moment(lead: "Time to sleep", clock: b.start, line: next)
            }
            return Moment(lead: "Sleep at", clock: b.start, line: next)
        case .wake: return tomorrow(app, dk)
        }
    }

    private static func trip(_ app: AppModel, _ b: DayPlan.Block, _ dk: String, _ sec: Double) -> Moment {
        guard let tp = b.trip else { return Moment(lead: b.name, clock: b.start) }
        let w = tp.pick, to = tp.dir == "to", now = Int(sec / 60)
        let left = { (m: Int) -> Double in Double(m * 60) - sec }
        let tapped = app.doneBlocks.contains(dk + "|ride-" + b.id), riding = tapped || now >= w.leave
        let there = to ? "at school \(IL.hhmm(w.arrive))" : "home \(IL.hhmm(w.arrive))"
        guard riding else {
            var m = Moment(lead: to ? "Leave at" : "Leave school at", clock: w.leave, trip: tp.dir)
            let s = left(w.leave)
            if s <= Double((to ? 90 : 45) * 60) { m.lead = "Leave in"; m.clock = nil; m.count = s; m.button = to ? "On the bus" : "On my way"; m.act = .ride(b.id) }
            m.line = to ? busLine(w) : (w.hzBus.map { "Bus \($0.line) at \(IL.hhmm($0.at)), train \(IL.hhmm(w.train.dep))." } ?? "Train \(IL.hhmm(w.train.dep)).") + " \(cap(there))."
            if to {
                if let bus = w.bus, let stop = app.commute.stop, let live = app.transit.liveBus(stop: stop, trip: bus, dk: dk), live.tracked, live.delay >= 2 {
                    m.line = "Bus \(bus.line) is \(live.delay) min late, so \(IL.hhmm(bus.at + live.delay)). \(cap(there))."
                }
                let d = w.arrive - tp.times.start
                if d > tp.times.lateOK { m.line += " That’s \(d) min late."; m.warn = true }
                else if d > 0 { m.line += " \(d) min late is ok." }
            }
            return m
        }
        // on the way: always counting to the next thing you have to do
        var legs = w.legs(tp.dir, walk: app.commute.walk1)
        // you said you're on the bus: nothing to wait for till the train
        let aboard = tapped && to ? legs.first { $0.kind == .bus && $0.at == w.bus?.at } : nil
        if let a = aboard, a.at > now { legs.removeAll { $0 == a } }
        if let l = legs.first(where: { $0.kind != .walk && $0.at * 60 > Int(sec) }) {
            let on = legs.first { $0.kind == .bus && $0.at * 60 <= Int(sec) && Int(sec) < $0.end * 60 } ?? (aboard.map { $0.at > now ? $0 : nil } ?? nil)
            let name = l.kind == .train ? "Train" : l.name
            let line = (on.map { "\($0.name) gets there \(IL.hhmm($0.end)). " } ?? "") + cap(there) + "."
            // riding a train with a bus after it: first you have to get off
            if let t = legs.first(where: { $0.kind == .train && $0.at * 60 <= Int(sec) && Int(sec) < $0.end * 60 }) {
                return Moment(lead: "Off the train in", count: left(t.end), line: "Then \(lowFirst(l.name)) at \(IL.hhmm(l.at)). \(cap(there)).", trip: tp.dir)
            }
            return Moment(lead: "\(name) in", count: left(l.at), line: line, trip: tp.dir)
        }
        if let t = legs.first(where: { $0.kind != .walk && $0.at * 60 <= Int(sec) && Int(sec) < $0.end * 60 }) {
            return Moment(lead: t.kind == .train ? "Off the train in" : "Off \(lowFirst(t.name)) in", count: left(t.end), line: "Then a \(w.arrive - t.end) min walk. \(cap(there)).", trip: tp.dir)
        }
        return Moment(lead: to ? "School in" : "Home in", count: left(w.arrive), line: to ? firstLesson(app, dk, now) : "", trip: tp.dir)
    }

    private static func school(_ app: AppModel, _ plan: DayPlan, _ b: DayPlan.Block, _ sec: Double) -> Moment {
        let now = Int(sec / 60), left = { (m: Int) -> Double in Double(m * 60) - sec }
        let real = lessons(app, plan.dk)
        if now < b.start { return Moment(lead: "School in", count: left(b.start), line: firstLesson(app, plan.dk, now)) }
        let out = "Out at \(IL.hhmm(b.end))."
        if let i = real.firstIndex(where: { $0.start <= now && now < $0.end }) {
            // double lessons count as one
            var j = i
            while j + 1 < real.count, real[j + 1].name == real[i].name, real[j + 1].start - real[j].end <= 5 { j += 1 }
            if j == real.count - 1 { return Moment(lead: "Out in", count: left(real[j].end), line: "\(real[i].name) is the last one.") }
            return Moment(lead: "\(real[i].name) ends in", count: left(real[j].end), line: "Then \(lowFirst(real[j + 1].name)). \(out)")
        }
        if let n = real.first(where: { $0.start > now }) { return Moment(lead: "Break ends in", count: left(n.start), line: "Then \(lowFirst(n.name)). \(out)") }
        return Moment(lead: "Out in", count: left(b.end), line: "")
    }

    private static func tomorrow(_ app: AppModel, _ dk: String) -> Moment {
        for i in 1...4 {
            let d = IL.add(dk, i)
            if let w = app.morning(d)?.pick { return Moment(lead: "\(IL.when(d)), leave at", clock: w.leave, line: busLine(w)) }
        }
        return Moment(lead: "All done", clock: IL.nowMin, line: "Nothing early tomorrow.")
    }

    // MARK: any other time today (dragging the ruler)

    static func at(_ app: AppModel, _ plan: DayPlan, _ m: Int) -> Moment {
        let dk = plan.dk
        let bed = plan.blocks.first { $0.kind == .sleep }?.start ?? 23 * 60
        let up = plan.blocks.first { $0.kind == .wake }?.start ?? 7 * 60
        if m < up || m >= bed { return Moment(lead: "Asleep", clock: m, line: m >= bed ? "Good night." : "Up at \(IL.hhmm(up)).") }
        // the shortest thing that's on then (a to-do inside a free hour beats the hour)
        let on = plan.blocks.filter { $0.kind != .wake && $0.kind != .sleep && $0.start <= m && m < $0.end }.min { ($0.end - $0.start) < ($1.end - $1.start) }
        guard let b = on else {
            let next = plan.blocks.first { $0.start > m && $0.kind != .wake }
            return Moment(lead: "Free", clock: m, line: next.map { "Till \(IL.hhmm($0.start)), then \(lowFirst($0.name))." } ?? "")
        }
        switch b.kind {
        case .tripTo, .tripHome:
            guard let tp = b.trip else { break }
            let w = tp.pick, there = tp.dir == "to" ? "At school \(IL.hhmm(w.arrive))." : "Home \(IL.hhmm(w.arrive))."
            let l = w.legs(tp.dir, walk: app.commute.walk1).last { $0.at <= m }
            let waiting = l.map { m >= $0.end } ?? false
            return Moment(lead: waiting ? "Waiting" : l.map { $0.kind == .walk ? $0.name : "On \($0.kind == .train ? "the train" : lowFirst($0.name))" } ?? b.name, clock: m, line: there, trip: tp.dir)
        case .school:
            let real = lessons(app, dk)
            if let l = real.first(where: { $0.start <= m && m < $0.end }) { return Moment(lead: l.name, clock: m, line: "Till \(IL.hhmm(l.end)). Out at \(IL.hhmm(b.end)).") }
            if let n = real.first(where: { $0.start > m }) { return Moment(lead: "Break", clock: m, line: "Till \(IL.hhmm(n.start)), then \(lowFirst(n.name)).") }
        default: break
        }
        return Moment(lead: b.name, clock: m, line: "Till \(IL.hhmm(b.end)).")
    }

    // MARK: words

    struct Lesson { let start: Int, end: Int, name: String, changed: Bool }
    static func lessons(_ app: AppModel, _ dk: String) -> [Lesson] { app.cached("lessons" + dk) { readLessons(app, dk) } }
    private static func readLessons(_ app: AppModel, _ dk: String) -> [Lesson] {
        app.school.lessons(dk, app.schoolSettings).periods.compactMap { p in
            guard !p.items.isEmpty, p.status != "cancelled", let s = IL.tm(p.start), let e = IL.tm(p.end) else { return nil }
            var seen = [String]()
            for i in p.items { let n = Subjects.name(i.subject); if !seen.contains(n) { seen.append(n) } }
            return Lesson(start: s, end: e, name: seen.sorted().prefix(2).enumerated().map { $0 == 0 ? $1 : lowFirst($1) }.joined(separator: " or "), changed: p.status == "changed" || p.status == "added")
        }
    }
    private static func firstLesson(_ app: AppModel, _ dk: String, _ now: Int) -> String {
        guard let f = lessons(app, dk).first else { return "" }
        if now >= f.start { return "\(f.name) started at \(IL.hhmm(f.start))." }
        return "\(f.name) first, at \(IL.hhmm(f.start))."
    }
    static func busLine(_ w: Way) -> String {
        (w.bus.map { "Bus \($0.line) at \(IL.hhmm($0.at))." } ?? "Train \(IL.hhmm(w.train.dep)).") + " At school \(IL.hhmm(w.arrive))."
    }
    private static func nextTrip(_ app: AppModel, after dk: String) -> String? {
        for i in 1...4 {
            let d = IL.add(dk, i)
            if let w = app.morning(d)?.pick { return "\(IL.when(d)), leave at \(IL.hhmm(w.leave))." }
        }
        return nil
    }
    private static func after(_ plan: DayPlan, _ b: DayPlan.Block) -> String {
        guard let n = plan.blocks.first(where: { $0.start >= b.end && $0.kind != .wake }) else { return "" }
        return "Then \(lowFirst(n.name))\(n.start - b.end > 20 ? " at \(IL.hhmm(n.start))" : "")."
    }
    private static func length(_ b: DayPlan.Block) -> String { b.kind == .study ? " for \(IL.span(b.end - b.start))" : "" }
    static func holiday(_ t: String) -> String { t.range(of: "\\p{Hebrew}", options: .regularExpression) != nil ? "Holiday" : t }
    static func cap(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}

/// "Then volleyball practice", but "Then FRC" (names in capitals stay as they are).
func lowFirst(_ s: String) -> String {
    guard let f = s.first, s.count > 1 else { return s }
    if ["English", "Hebrew", "Arabic", "French", "Bible"].contains(where: { s.hasPrefix($0) }) { return s }
    let second = s[s.index(after: s.startIndex)]
    return second.isUppercase ? s : f.lowercased() + s.dropFirst()
}
