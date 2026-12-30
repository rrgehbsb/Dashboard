import Foundation

/// Your day as blocks on a timeline: the trip to school, school, the trip home, study
/// before tests, to-dos with a time, sleep. Blocks end by the clock on their own;
/// tapping Done is optional (it just moves on early).
struct DayPlan {
    enum Kind: String { case wake, tripTo, school, tripHome, study, task, routine, sleep }
    struct Block: Identifiable {
        let id: String
        let kind: Kind
        let start: Int
        let end: Int
        let name: String
        let note: String
        var trip: TripPlan? = nil
    }

    let dk: String
    var blocks: [Block] = []
    var times: DayTimes? = nil
    var holiday: String? = nil
    var morning: TripPlan? = nil
    var afternoon: TripPlan? = nil

    @MainActor
    static func build(_ app: AppModel, dk: String) -> DayPlan {
        var p = DayPlan(dk: dk)
        p.holiday = app.school.holiday(dk)?.title
        let T = app.dayTimes(dk)
        p.times = T
        var homeAt: Int? = nil
        if let T {
            let m = app.morning(dk)
            p.morning = m
            if let m {
                let w = m.pick
                p.blocks.append(Block(id: "wake", kind: .wake, start: w.leave - 45, end: w.leave - 45, name: "Wake up", note: ""))
                let name = w.bus.map { "Bus \($0.line)" } ?? "Leave for school"
                p.blocks.append(Block(id: "to", kind: .tripTo, start: w.leave, end: w.arrive, name: name, note: "at school \(IL.hhmm(w.arrive))", trip: m))
            }
            p.blocks.append(Block(id: "school", kind: .school, start: T.start, end: T.end, name: "School", note: "till \(IL.hhmm(T.end))"))
            let a = app.afternoon(dk)
            p.afternoon = a
            if let a {
                let w = a.pick
                p.blocks.append(Block(id: "home", kind: .tripHome, start: w.leave, end: w.arrive, name: "Ride home", note: "home \(IL.hhmm(w.arrive))", trip: a))
                homeAt = w.arrive
            } else { homeAt = T.end + 60 }
        }
        // what repeats today (practice, FRC, gym…)
        let rt = app.routine(on: dk)
        for r in rt {
            p.blocks.append(Block(id: "rt-\(r.id)", kind: .routine, start: r.start, end: r.end, name: r.name, note: "till \(IL.hhmm(r.end))"))
        }
        // study before tests: your hours per test, split over the three days before it.
        // Study first and hobbies after (or the other way round), never on top of them.
        let tests = app.schoolItems(from: IL.add(dk, 1), days: 2).filter { $0.kind == "test" }
        let quarter = { (m: Int) in Int((Double(m) / 15).rounded(.up)) * 15 }
        let home = homeAt ?? 16 * 60
        var at = quarter(home + 30)
        // sleep: 8 hours before tomorrow's wake-up
        let tm = app.morning(IL.add(dk, 1))
        let bed = tm.map { min(23 * 60 + 30, max(21 * 60, $0.pick.leave - 45 - 8 * 60 + 1440)) } ?? 23 * 60
        var busy = rt.filter { $0.end > at }.map { ($0.start, $0.end) }
        if !app.studyFirst, let last = busy.map(\.1).max() { at = quarter(last + 15) }
        for t in tests.prefix(3) {
            let d = IL.daysFrom(t.dk, to: dk)
            let len = app.studyMinutes(daysBefore: d)
            guard len > 0 else { continue }
            guard let (from, to) = studySlot(from: at, bed: bed, busy: busy, len: len) else { continue }
            let subject = t.title.replacingOccurrences(of: " test", with: "").replacingOccurrences(of: " quiz", with: "")
            p.blocks.append(Block(id: "study-\(t.id)", kind: .study, start: from, end: to, name: "Study \(subject)",
                                  note: "\(IL.span(to - from)) · test \(IL.whenMid(t.dk))"))
            busy.append((from, to))
        }
        // to-dos with a time
        for t in app.todos(dk) where t.at != nil && !t.done {
            p.blocks.append(Block(id: "task-\(t.index)", kind: .task, start: t.at!, end: t.at! + 45, name: t.text, note: ""))
        }
        if let tm {
            let busNote = tm.pick.bus.map { "tomorrow’s bus \(IL.hhmm($0.at))" } ?? "tomorrow’s train \(IL.hhmm(tm.pick.train.dep))"
            p.blocks.append(Block(id: "sleep", kind: .sleep, start: bed, end: bed + 15, name: "Sleep", note: "8 h before \(busNote)"))
        } else {
            p.blocks.append(Block(id: "sleep", kind: .sleep, start: bed, end: bed + 15, name: "Sleep", note: "nothing early tomorrow"))
        }
        p.blocks.sort { ($0.start, $0.end) < ($1.start, $1.end) }
        return p
    }

    /// Where a study session fits between `from` and bedtime, around what's busy: the first gap
    /// that holds all of it, else the longest gap (shorter session), else nothing. Never past bedtime.
    static func studySlot(from: Int, bed: Int, busy: [(Int, Int)], len: Int) -> (Int, Int)? {
        var gaps: [(Int, Int)] = [], at = from
        for b in busy.sorted(by: { $0.0 < $1.0 }) where b.1 > at {
            if b.0 > at { gaps.append((at, min(b.0, bed))) }
            at = max(at, Int((Double(b.1 + 15) / 15).rounded(.up)) * 15)
        }
        gaps.append((at, bed))
        func size(_ g: (Int, Int)) -> Int { g.1 > g.0 ? (g.1 - g.0) / 15 * 15 : 0 }
        var best = gaps[0]
        for g in gaps.dropFirst() where size(g) > size(best) { best = g }
        let g = gaps.first { size($0) >= len } ?? best
        let n = min(len, size(g))
        return n >= 30 ? (g.0, g.0 + n) : nil
    }

    /// The block that's on now or next (skipping ones you marked done).
    func current(now: Int, done: Set<String>) -> Block? {
        blocks.first { b in
            guard !done.contains(dk + "|" + b.id) else { return false }
            if b.kind == .wake { return false }
            return b.end > now || (b.kind == .sleep && now < b.start + 60)
        }
    }

    func rest(after b: Block?, done: Set<String>) -> [Block] {
        guard let b, let i = blocks.firstIndex(where: { $0.id == b.id }) else { return [] }
        return blocks[(i + 1)...].filter { $0.kind != .wake && !done.contains(dk + "|" + $0.id) }
    }
}
