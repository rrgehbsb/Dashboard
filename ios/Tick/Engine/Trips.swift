import ActivityKit
import Foundation
import UIKit
import UserNotifications

/// The lock-screen countdown (Live Activity) and the "leave soon" reminders.
/// Free Apple accounts can't send pushes, so everything is planned on the phone ahead of time:
/// the next four trips' countdowns start by themselves, and so do the reminders.
@MainActor
enum Trips {
    static var notificationsOn: Bool {
        get { UserDefaults.standard.object(forKey: "tick.notify") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "tick.notify") }
    }

    static func update(_ app: AppModel) {
        let today = IL.today, now = IL.nowMin
        // the trip that's on, or about to start
        var active: (DayPlan.Block, TripPlan)? = nil
        for b in app.plan(today).blocks {
            guard let tp = b.trip, !app.doneBlocks.contains(today + "|" + b.id) else { continue }
            if now < tp.pick.arrive && now >= tp.pick.leave - early(tp) { active = (b, tp); break }
        }
        // and the next ones: iOS puts those on the lock screen by itself when it's time,
        // even if Tick isn't opened for days
        var later: [TripPlan] = []
        for i in 0..<4 {
            let dk = IL.add(today, i)
            for t in [app.morning(dk), app.afternoon(dk)].compactMap({ $0 }) where later.count < 4 {
                if t.dk == active?.1.dk && t.dir == active?.1.dir { continue }
                if IL.date(dk, t.pick.leave - early(t)) > IL.now { later.append(t) }
            }
        }
        sync(app, active: active.map { ($0.1, app.doneBlocks.contains(today + "|ride-" + $0.0.id) || now >= $0.1.pick.leave) }, later: later)
        if !app.demo { schedule(app) }
    }

    /// How long before leaving it shows up: 45 minutes in the morning, 20 before going home.
    private static func early(_ t: TripPlan) -> Int { t.dir == "to" ? 45 : 20 }

    private static func content(_ app: AppModel, _ tp: TripPlan, riding: Bool, from: Date? = nil) -> TripAttributes.ContentState {
        let tapped = app.doneBlocks.contains(tp.dk + "|ride-" + tp.dir)
        let w = tp.pick, to = tp.dir == "to"
        let at = { (m: Int) -> Date in IL.real(IL.date(tp.dk, m)) }
        let steps = w.legs(tp.dir, walk: app.commute.walk1).filter { $0.kind != .walk }.map {
            TripAttributes.Step(at: at($0.at), name: $0.kind == .train ? "Train" : $0.name, icon: $0.kind == .train ? "tram.fill" : "bus.fill")
        }
        let leave = at(w.leave)
        let s = TripAttributes.ContentState(stage: riding ? "riding" : "leave", target: leave, from: from ?? min(Date(), leave),
                                            lead: "Leave in", steps: steps, arrive: at(w.arrive), place: to ? "school" : "home", shift: IL.shift)
        return riding ? (tapped ? s.aboard : s).moved(to: Date()) : s
    }

    private static func sync(_ app: AppModel, active: (TripPlan, Bool)?, later: [TripPlan]) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        var have = Activity<TripAttributes>.activities.filter { $0.activityState != .dismissed && $0.activityState != .ended }
        func take(_ t: TripPlan) -> Activity<TripAttributes>? {
            guard let i = have.firstIndex(where: { $0.attributes.trip == t.dir && $0.attributes.day == t.dk }) else { return nil }
            return have.remove(at: i)
        }
        let old = have
        if let (t, riding) = active {
            var s = content(app, t, riding: riding)
            if let a = take(t), a.activityState != .pending {
                // "On the bus" on the lock screen already moved it on: keep that
                if a.content.state.stage == "riding" && s.stage == "leave" { s = content(app, t, riding: true) }
                if !same(a.content.state, s) { Task { await a.update(ActivityContent(state: s, staleDate: s.target)) } }
            } else {
                for a in old where a.attributes.trip == t.dir && a.attributes.day == t.dk { Task { await a.end(nil, dismissalPolicy: .immediate) } }
                _ = try? Activity.request(attributes: TripAttributes(trip: t.dir, day: t.dk), content: ActivityContent(state: s, staleDate: s.target), pushType: nil)
            }
        }
        // only while Tick is open: iOS doesn't let an app plan these from the background
        guard UIApplication.shared.applicationState != .background else { return }
        for t in later {
            let start = IL.real(IL.date(t.dk, t.pick.leave - early(t)))
            let s = content(app, t, riding: false, from: start)
            if let a = take(t) {
                if same(a.content.state, s) { continue }
                Task { await a.end(nil, dismissalPolicy: .immediate) }
            }
            let bus = s.steps.first
            let alert = AlertConfiguration(title: t.dir == "to" ? "Leave in \(early(t)) minutes" : "Leave school in \(early(t)) minutes",
                                           body: "\(bus?.name ?? "Train") at \(IL.hhmm(t.pick.legs(t.dir, walk: app.commute.walk1).first { $0.kind != .walk }?.at ?? t.pick.leave)).", sound: .named("quiet.caf"))
            _ = try? Activity.request(attributes: TripAttributes(trip: t.dir, day: t.dk), content: ActivityContent(state: s, staleDate: s.target), pushType: nil,
                                      style: .standard, alertConfiguration: alert, start: start)
        }
        for a in have { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    /// Only what you'd see counts as a change (the ruler keeps the start it began with).
    private static func same(_ a: TripAttributes.ContentState, _ b: TripAttributes.ContentState) -> Bool {
        a.stage == b.stage && abs(a.target.timeIntervalSince(b.target)) < 2 && a.lead == b.lead && abs(a.arrive.timeIntervalSince(b.arrive)) < 2 && a.steps.map(\.name) == b.steps.map(\.name)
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
