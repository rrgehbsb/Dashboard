import ActivityKit
import Foundation
import UserNotifications

/// The lock screen during a workout, and the sound when the rest is over.
@MainActor
enum TankLive {
    static func state(_ m: TankModel) -> TankAttributes.ContentState? {
        guard let n = m.next else {
            guard let w = m.workout, let f = m.finish else { return nil }
            let best = f.news.isEmpty ? "\(f.sets) sets" : "A new best on \(ListFormatter.localizedString(byJoining: f.news.map(\.name)))"
            return .init(mode: .done, lift: "\(w.name), done in", big: String(max(1, f.minutes)), unit: "min", todo: best, count: "")
        }
        let l = n.lift
        var s = TankAttributes.ContentState(mode: .set, lift: l.name, big: n.w.map(Gym.num) ?? String(n.r), unit: l.body ? "reps" : l.gear == .hands ? "\(l.unit) each" : l.unit,
                                            todo: l.body ? "" : "\(n.r) \(n.r == 1 ? "rep" : "reps")", count: "set \(n.set + 1) of \(max(l.sets, n.set + 1))")
        if let r = m.resting { s.mode = .rest; s.from = r.from; s.until = r.until; s.got = m.lastSet.map { Int($0.val.r) } }
        return s
    }
    private static var cards: [Activity<TankAttributes>] { Activity<TankAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale } }

    /// Something changed: the card follows. The first set of the day puts it there.
    static func show(_ m: TankModel, force: Bool = false) {
        guard let s = state(m) else { return end() }
        let mine = cards, started = m.finish != nil
        if s.mode == .done {
            // stays for a few minutes, then it goes by itself
            for a in mine { Task { await a.end(ActivityContent(state: s, staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(600))) } }
            return
        }
        let c = ActivityContent(state: s, staleDate: s.until ?? Date().addingTimeInterval(45 * 60))
        if let a = mine.first {
            Task { await a.update(c) }
            mine.dropFirst().forEach { x in Task { await x.end(nil, dismissalPolicy: .immediate) } }
        } else if (started || force), ActivityAuthorizationInfo().areActivitiesEnabled {
            for a in Activity<TankAttributes>.activities where a.attributes.day == IL.today { Task { await a.end(nil, dismissalPolicy: .immediate) } }
            _ = try? Activity.request(attributes: TankAttributes(day: IL.today), content: c)
        }
    }
    static func end() { for a in cards { Task { await a.end(nil, dismissalPolicy: .immediate) } } }

    /// Gym in your routine (Tick): the first set is on the lock screen when it starts, nothing to open.
    static func plan(_ m: TankModel) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // a card from another day, or from a workout you walked away from
        for a in cards where a.attributes.day != IL.today || (m.next == nil && m.finish == nil) { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        // still there from before the app was closed: bring it up to date
        if m.next != nil || m.finish != nil, cards.contains(where: { $0.attributes.day == IL.today }) { show(m) }
        let set = Activity<TankAttributes>.activities.filter { $0.activityState == .pending }
        var want: [String: Date] = [:]
        if m.offers, m.shows.gym, m.next != nil {
            for i in 0..<5 {
                let dk = IL.add(IL.today, i)
                if i == 0, m.finish != nil { continue }
                if let g = m.gymTime(dk), IL.date(dk, g.start) > IL.now { want[dk] = IL.real(IL.date(dk, g.start)) }
            }
        }
        guard let s = state(m), s.mode == .set else { set.forEach { a in Task { await a.end(nil, dismissalPolicy: .immediate) } }; return }
        for a in set {
            if want[a.attributes.day] != nil, a.content.state == s { want[a.attributes.day] = nil } else { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        }
        for (dk, at) in want {
            _ = try? Activity.request(attributes: TankAttributes(day: dk), content: ActivityContent(state: s, staleDate: at.addingTimeInterval(2 * 3600)), pushType: nil,
                                      style: .standard, alertConfiguration: .init(title: "Gym", body: "\(s.lift), \(s.big) \(s.unit)", sound: .named("quiet.caf")), start: at)
        }
    }

    // MARK: the bell

    static func ring(_ m: TankModel, _ r: Rest) {
        let left = r.until.timeIntervalSinceNow
        guard left > 1, let n = m.next else { return quiet() }
        let c = UNMutableNotificationContent()
        c.title = n.lift.name
        c.body = n.lift.body ? "\(n.r) reps, set \(n.set + 1) of \(max(n.lift.sets, n.set + 1))." : "\(Gym.num(n.w ?? 0)) \(n.lift.unit), \(n.r) reps. Set \(n.set + 1) of \(max(n.lift.sets, n.set + 1))."
        c.sound = UNNotificationSound(named: UNNotificationSoundName("rest.caf"))
        c.threadIdentifier = "rest"
        let q = UNNotificationRequest(identifier: "rest", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false))
        Task {
            let center = UNUserNotificationCenter.current()
            if await center.notificationSettings().authorizationStatus == .notDetermined, !m.demo { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
            try? await center.add(q)
        }
    }
    static func quiet() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["rest"])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["rest"])
    }
}
