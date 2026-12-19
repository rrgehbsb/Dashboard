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
        let busy = rt.filter { $0.end > at }.map { ($0.start, $0.end) }
        if !app.studyFirst, let last = busy.map(\.1).max() { at = quarter(last + 15) }
        for t in tests.prefix(3) {
            let d = IL.daysFrom(t.dk, to: dk)
            let len = app.studyMinutes(daysBefore: d)
            guard len > 0 else { continue }
            var guardN = 0
            while let b = busy.first(where: { at < $0.1 && at + len > $0.0 }), guardN < 8 { at = quarter(b.1 + 15); guardN += 1 }
            let subject = t.title.replacingOccurrences(of: " test", with: "").replacingOccurrences(of: " quiz", with: "")
            p.blocks.append(Block(id: "study-\(t.id)", kind: .study, start: at, end: at + len, name: "Study \(subject)",
                                  note: "\(IL.span(len)) · test \(IL.whenMid(t.dk))"))
            at += len + 15
        }
        // to-dos with a time
        for t in app.todos(dk) where t.at != nil && !t.done {
            p.blocks.append(Block(id: "task-\(t.index)", kind: .task, start: t.at!, end: t.at! + 45, name: t.text, note: ""))
        }
        // sleep: 8 hours before tomorrow's wake-up
        let tomorrow = IL.add(dk, 1)
        if let tm = app.morning(tomorrow) {
            let wake = tm.pick.leave - 45
            let sleep = min(23 * 60 + 30, max(21 * 60, wake - 8 * 60 + 1440))
            let busNote = tm.pick.bus.map { "tomorrow’s bus \(IL.hhmm($0.at))" } ?? "tomorrow’s train \(IL.hhmm(tm.pick.train.dep))"
            p.blocks.append(Block(id: "sleep", kind: .sleep, start: sleep, end: sleep + 15, name: "Sleep", note: "8 h before \(busNote)"))
        } else {
            p.blocks.append(Block(id: "sleep", kind: .sleep, start: 23 * 60, end: 23 * 60 + 15, name: "Sleep", note: "nothing early tomorrow"))
        }
        p.blocks.sort { ($0.start, $0.end) < ($1.start, $1.end) }
        return p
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
