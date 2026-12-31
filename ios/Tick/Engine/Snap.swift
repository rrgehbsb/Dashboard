import ActivityKit
import AppIntents
import BackgroundTasks
import Foundation
import WidgetKit

/// Leaves the next days in the shared folder for the widgets, whenever something changed.
@MainActor
enum Snap {
    private static var last: Data? = nil
    private static var waiting: Task<Void, Never>? = nil

    /// Soon (many changes in a row become one).
    static func soon(_ app: AppModel) {
        waiting?.cancel()
        waiting = Task { try? await Task.sleep(nanoseconds: 700_000_000); if !Task.isCancelled { write(app) } }
    }

    static func write(_ app: AppModel) {
        guard app.signedIn || app.demo, app.transit.loaded || app.dash != nil else { return }
        var s = make(app)
        s.made = Date(timeIntervalSince1970: 0) // compare without the time it was made
        s.shift = 0
        let enc = JSONEncoder(); enc.outputFormatting = .sortedKeys
        let d = try? enc.encode(s)
        guard d != last else { return }
        last = d
        s.made = Date(); s.shift = IL.shift
        Box.write(s, TickSnap.file)
        WidgetCenter.shared.reloadAllTimelines()
    }
    static func clear() { last = nil; Box.remove(TickSnap.file); WidgetCenter.shared.reloadAllTimelines() }

    static func make(_ app: AppModel) -> TickSnap {
        var s = TickSnap()
        s.days = (0..<4).map { day(app, IL.add(IL.today, $0), now: $0 == 0 ? IL.nowMin : 0) }
        let t = IL.today
        let open = app.todos(t).filter { !$0.done || $0.id == app.lastDone }
        let hw = app.homeworkNow()
        let all = open.map { TickSnap.Todo(id: $0.id, text: $0.text, note: $0.at.map(IL.hhmm), done: $0.done) }
            + hw.map { TickSnap.Todo(id: "hw:" + $0.id, text: $0.title, note: IL.whenMid($0.dk), done: $0.done) }
        s.todos = Array(all.prefix(8))
        s.more = max(0, all.count - 8)
        return s
    }

    private static func day(_ app: AppModel, _ dk: String, now: Int) -> TickSnap.Day {
        let plan = app.plan(dk), shape = DayShape(app, plan)
        // every minute where the sentence could change
        var at: Set<Int> = [0, now]
        for b in plan.blocks { at.formUnion([b.start, b.end, b.start - 75, b.start - 74]) }
        for l in Moments.lessons(app, dk) { at.formUnion([l.start, l.end]) }
        for (t, early) in [(plan.morning, 90), (plan.afternoon, 45)] {
            guard let t else { continue }
            at.formUnion([t.pick.leave, t.pick.leave - early, t.pick.arrive])
            for l in t.pick.legs(t.dir, walk: app.commute.walk1) { at.formUnion([l.at, l.end]) }
        }
        var says: [TickSnap.Say] = []
        for m in at.filter({ $0 >= 0 && $0 < 1440 }).sorted() {
            let x = Moments.now(app, plan, sec: Double(m) * 60)
            let say = TickSnap.Say(from: m, lead: x.lead, target: x.count.map { Double(m) * 60 + $0 }, clock: x.clock, line: x.line)
            if let p = says.last, p.lead == say.lead, p.target == say.target, p.clock == say.clock, p.line == say.line { continue }
            says.append(say)
        }
        let marks = stride(from: 0, to: 1440, by: 5).map { String(shape.level($0).rawValue) }.joined()
        return TickSnap.Day(dk: dk, says: says, marks: marks,
                            names: shape.blocks.filter { $0.kind != .wake && $0.kind != .sleep }.map { TickSnap.Name(at: $0.start, text: $0.name, level: shape.level($0).rawValue) },
                            leave: plan.morning?.pick.leave, out: plan.times?.end)
    }

    // MARK: fresh while you're not looking (iOS decides when; a few times a day)

    static let task = "io.github.rrgehbsb.tick.refresh"
    static func planRefresh() {
        let r = BGAppRefreshTaskRequest(identifier: task)
        // right after you should have arrived, so the countdown leaves the lock screen by itself
        let there = Activity<TripAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale }.map { $0.content.state.arrive.addingTimeInterval(120) }.min()
        r.earliestBeginDate = min(there.map { max($0, Date().addingTimeInterval(60)) } ?? .distantFuture, Date().addingTimeInterval(45 * 60))
        try? BGTaskScheduler.shared.submit(r)
    }
}

extension AppModel {
    /// A to-do ticked on the Home Screen (the app was woken for it).
    func tickFromWidget(_ id: String, _ text: String) async {
        if id.hasPrefix("hw:") {
            let h = String(id.dropFirst(3))
            setHomework(h, done: !(homeworkNow().first { $0.id == h }?.done ?? false))
        }
        else {
            let l = todos(IL.today)
            guard let t = l.first(where: { $0.id == id && $0.text == text }) ?? l.first(where: { $0.text == text }) else { return }
            toggle(t)
        }
        undo = nil
        Snap.write(self)
        await saveNow()
    }
}

extension AppModel {
    /// "On the bus" on the lock screen: the same as tapping it here, so friends see it.
    func rideFromLock() async {
        await ready()
        guard let t = currentTrip, let b = plan(t.dk).blocks.first(where: { $0.trip?.dir == t.dir }) else { return }
        doneBlocks.insert(t.dk + "|ride-" + b.id)
        RideWatch.shared.tapped(t)
        refreshTrips()
    }
}

/// "Hey Siri, when do I leave" and the buttons in Shortcuts.
struct LeaveIntent: AppIntent {
    static let title: LocalizedStringResource = "When do I leave?"
    static let description = IntentDescription("Says when to leave and which bus to take.")
    init() {}
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = await FromWidget.leave?() ?? "Open Tick once first."
        return .result(dialog: IntentDialog(stringLiteral: s))
    }
}

struct TickShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LeaveIntent(), phrases: ["When do I leave in \(.applicationName)", "\(.applicationName) when do I leave"], shortTitle: "When do I leave?", systemImageName: "figure.walk")
        AppShortcut(intent: AddIntent(), phrases: ["Add to \(.applicationName)", "New \(.applicationName) to-do"], shortTitle: "Add", systemImageName: "plus")
    }
}
