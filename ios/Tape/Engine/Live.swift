import ActivityKit
import Foundation

/// The lock screen while it tapes, and the "Record school" button that shows up by itself
/// before the first lesson.
@MainActor
enum Live {
    static func state(_ r: Rec) -> TapeAttributes.ContentState {
        let then = r.next.map { "Then \(Subjects.name($0.subject)) at \(IL.hhmm($0.start))" }
        if let l = r.lesson {
            return .init(mode: r.phase == .paused ? .paused : .on, name: l.name, from: Date().addingTimeInterval(-r.seconds),
                         to: r.slot.map { IL.real(IL.date(IL.today, $0.end)) }, marks: l.marks.count, next: then)
        }
        return .init(mode: .waiting, name: r.next.map { Subjects.name($0.subject) } ?? "Tape", from: Date(), to: r.next.map { IL.real(IL.date(IL.today, $0.start)) }, next: nil)
    }

    static func show(_ r: Rec) {
        guard r.running else { return }
        let s = state(r), c = ActivityContent(state: s, staleDate: s.to?.addingTimeInterval(600))
        let mine = Activity<TapeAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
        if let a = mine.first { Task { await a.update(c) }; mine.dropFirst().forEach { x in Task { await x.end(nil, dismissalPolicy: .immediate) } }; return }
        // the morning's button gives way to the real thing
        for a in Activity<TapeAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        _ = try? Activity.request(attributes: TapeAttributes(day: IL.today), content: c)
    }
    static func end() {
        for a in Activity<TapeAttributes>.activities where a.content.state.mode != .ready { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    /// Ten minutes before school the lock screen offers to tape the day: one tap, nothing to open.
    static func plan(_ m: TapeModel) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if !Rec.shared.running { end() }        // left over from a tape that was cut off (the phone died, the app was closed)
        let set = Activity<TapeAttributes>.activities.filter { $0.content.state.mode == .ready }
        guard m.offers, !Rec.shared.running else { set.forEach { a in Task { await a.end(nil, dismissalPolicy: .immediate) } }; return }
        var want: [String: Slot] = [:]
        for i in 0..<5 {
            let dk = IL.add(IL.today, i)
            if let f = m.slots(dk).first, IL.date(dk, f.start - 10) > IL.now { want[dk] = f }
        }
        for a in set {
            let s = want[a.attributes.day]
            if let s, a.content.state.name == Subjects.name(s.subject), a.content.state.to == IL.real(IL.date(a.attributes.day, s.start)) { want[a.attributes.day] = nil }
            else { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        }
        for (dk, s) in want {
            let at = IL.real(IL.date(dk, s.start - 10)), bell = IL.real(IL.date(dk, s.start))
            let st = TapeAttributes.ContentState(mode: .ready, name: Subjects.name(s.subject), from: at, to: bell)
            _ = try? Activity.request(attributes: TapeAttributes(day: dk), content: ActivityContent(state: st, staleDate: IL.real(IL.date(dk, s.end))), pushType: nil,
                                      style: .standard, alertConfiguration: .init(title: "School", body: "Record today?", sound: .named("quiet.caf")), start: at)
        }
    }
}
