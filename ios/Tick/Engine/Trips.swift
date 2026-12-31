import ActivityKit
import Foundation
import UserNotifications

/// The lock-screen countdown (Live Activity) and the "leave soon" reminders.
/// Free Apple accounts can't send pushes, so: the countdown ticks on its own once it's
/// started, and reminders are scheduled on the phone ahead of time.
@MainActor
enum Trips {
    static var notificationsOn: Bool {
        get { UserDefaults.standard.object(forKey: "tick.notify") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "tick.notify") }
    }

    static func update(_ app: AppModel) {
        let today = IL.today
        let p = app.plan(today)
        let now = IL.nowMin
        // the trip on now or within the next 2 hours
        var active: (DayPlan.Block, TripPlan)? = nil
        for b in p.blocks {
            guard let tp = b.trip, !app.doneBlocks.contains(today + "|" + b.id) else { continue }
            if now < tp.pick.arrive && tp.pick.leave - now <= 120 { active = (b, tp); break }
        }
        if let (b, tp) = active { show(app, b, tp, riding: app.doneBlocks.contains(today + "|ride-" + b.id) || now >= tp.pick.leave) }
        else { endAll() }
        if !app.demo { schedule(app) }
    }

    private static func content(_ app: AppModel, _ tp: TripPlan, riding: Bool) -> TripAttributes.ContentState {
        let w = tp.pick, to = tp.dir == "to"
        let legs = w.legs(tp.dir, walk: app.commute.walk1)
        let steps = legs.filter { $0.kind != .walk }.map {
            TripAttributes.Step(at: IL.date(tp.dk, $0.at), name: $0.kind == .train ? "Train" : $0.name, icon: $0.kind == .train ? "tram.fill" : "bus.fill")
        }
        let leave = IL.date(tp.dk, w.leave)
        let s = TripAttributes.ContentState(stage: riding ? "riding" : "leave", target: leave, from: max(leave.addingTimeInterval(-3600), min(IL.now, leave)),
                                            lead: "Leave in", steps: steps, arrive: IL.date(tp.dk, w.arrive), place: to ? "school" : "home")
        return riding ? s.moved(to: IL.now) : s
    }

    private static func show(_ app: AppModel, _ b: DayPlan.Block, _ tp: TripPlan, riding: Bool) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        var s = content(app, tp, riding: riding)
        let stale = s.arrive.addingTimeInterval(10 * 60)
        if let a = Activity<TripAttributes>.activities.first(where: { $0.attributes.trip == tp.dir }) {
            // "On my way" on the lock screen already switched it to riding: keep that
            if a.content.state.stage == "riding" && s.stage == "leave" { s = content(app, tp, riding: true) }
            if !same(a.content.state, s) { Task { await a.update(ActivityContent(state: s, staleDate: stale)) } }
        } else {
            for a in Activity<TripAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
            _ = try? Activity.request(attributes: TripAttributes(trip: tp.dir), content: ActivityContent(state: s, staleDate: stale), pushType: nil)
        }
    }

    /// Only what you'd see counts as a change (the ruler keeps the start it began with).
    private static func same(_ a: TripAttributes.ContentState, _ b: TripAttributes.ContentState) -> Bool {
        a.stage == b.stage && a.target == b.target && a.lead == b.lead && a.arrive == b.arrive && a.steps == b.steps
    }

    static func endAll() {
        for a in Activity<TripAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    /// "Leave in 10 minutes" for today's and tomorrow's trips (opening it starts the
    /// lock-screen countdown).
    private static func schedule(_ app: AppModel) {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: (0..<8).map { "trip-\($0)" })
        guard notificationsOn else { return }
        var n = 0
        for dk in [IL.today, IL.add(IL.today, 1)] {
            for tp in [app.morning(dk), app.afternoon(dk)].compactMap({ $0 }) {
                let w = tp.pick
                let mins = tp.dir == "to" ? 10 : 5
                let fire = IL.date(dk, w.leave - mins)
                guard fire > Date() else { continue }
                let body = tp.dir == "to"
                    ? (w.bus.map { "Bus \($0.line) at \(IL.hhmm($0.at)), train \(IL.hhmm(w.train.dep)). At school \(IL.hhmm(w.arrive))." } ?? "Train \(IL.hhmm(w.train.dep)). At school \(IL.hhmm(w.arrive)).")
                    : "Train \(IL.hhmm(w.train.dep)). Home \(IL.hhmm(w.arrive))."
                let content = UNMutableNotificationContent()
                content.title = tp.dir == "to" ? "Leave in \(mins) minutes" : "Leave school in \(mins) minutes"
                content.body = body
                content.sound = .default
                let comps = IL.cal.dateComponents(in: IL.tz, from: fire)
                let trig = UNCalendarNotificationTrigger(dateMatching: DateComponents(calendar: IL.cal, timeZone: IL.tz, year: comps.year, month: comps.month, day: comps.day, hour: comps.hour, minute: comps.minute), repeats: false)
                c.add(UNNotificationRequest(identifier: "trip-\(n)", content: content, trigger: trig))
                n += 1
            }
        }
    }

    static func askPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }
}
