import Foundation
import Observation
import SwiftUI
import UIKit

/// Everything the screens share: sign-in, the synced rows, timetables, undo.
@MainActor @Observable
final class AppModel: KnowsSchool {
    static let shared = AppModel()
    let supa = Supa()
    let transit = Transit()
    let school = School()
    let demo: Bool

    private(set) var signedIn = false
    private(set) var dash: CloudRow?      // uid:dashboard — to-dos (goals:YYYY-MM-DD)
    private(set) var schoolRow: CloudRow? // uid:school — trip settings, timetable settings, tests, homework
    private(set) var settingsRow: CloudRow? // uid:settings — name, look, routine, study
    let friends = Friends()
    var light: Bool = Box.light { didSet { if light != Box.light { Box.light = light } } }
    var undo: UndoItem? = nil
    var toast: String? = nil
    /// The first-open questions (class, groups, bus stop, late) are on screen.
    var setupOpen = false
    /// The You page (behind the round letter) and the Add anything sheet (the round +).
    var youOpen = false
    var addOpen = false
    var weekFocus: String? // the day the Week tab should open on (from the tests line on Today)
    /// The to-do you just ticked stays on Today, crossed out ("dk#index").
    var lastDone: String? = nil
    var lastDoneAt = Date.distantPast
    /// Blocks you tapped Done on, per day ("dk|blockId")
    var doneBlocks: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "tick.doneBlocks") ?? []) {
        didSet { UserDefaults.standard.set(Array(doneBlocks.filter { $0 >= IL.add(IL.today, -2) }), forKey: "tick.doneBlocks") }
    }
    private var pollTask: Task<Void, Never>?
    private var undoTask: Task<Void, Never>?

    init() {
        demo = UserDefaults.standard.bool(forKey: "demo")
        if demo { startDemo(); if UserDefaults.standard.bool(forKey: "demoNew") { setupOpen = true } }
        else if supa.session != nil { startRows() }
        transit.warm()
        school.warm(cls: schoolSettings.cls)
    }

    // MARK: session

    private func startRows() {
        dash = CloudRow(area: "dashboard", supa: supa)
        schoolRow = CloudRow(area: "school", supa: supa)
        settingsRow = CloudRow(area: "settings", supa: supa)
        friends.attach(supa)
        signedIn = true
    }

    func signIn(email: String, password: String) async throws {
        try await supa.signIn(email: email, password: password)
        startRows()
        await wake()
    }

    func signUp(name: String, email: String, password: String) async throws {
        try await supa.signUp(name: name, email: email, password: password)
        startRows()
        // the same first settings the website writes for a new account
        try? await supa.patchRow("settings", ["name": .str(name), "ui": "tick", "v3Archive": 1, "setupDone": true, "lang": "en",
                                              "_pushAt": .num((Date().timeIntervalSince1970 * 1000).rounded())])
        try? await supa.patchRow("_migrated", ["done": true, "newUser": true, "at": .str(ISO8601DateFormatter().string(from: Date()))])
        await wake()
    }

    func signOut() {
        Task {
            await flushAll()
            supa.signOut()
            dash = nil; schoolRow = nil; settingsRow = nil
            friends.reset()
            signedIn = false
            Trips.endAll()
            Snap.clear()
        }
    }

    /// App opened / came back: fetch everything, carry over unfinished to-dos.
    func wake() async {
        sharedSignIn()
        if light != Box.light { light = Box.light } // changed in Tape or Tank
        guard signedIn || demo else { return }
        if !demo, !(await supa.accountExists()) { accountGone(); return }
        async let a: Void = transit.load()
        async let b: Void = pullAll()
        _ = await (a, b)
        if !demo { rollover() }
        // a new account (or one that never finished setting up): ask the few questions first
        if !demo, needsSetup { setupOpen = true }
        await school.load(cls: schoolSettings.cls)
        refreshTrips()
        RideWatch.shared.refresh() // the stop's place comes with the timetable
        Task { await friends.load(self) }
        startPolling()
    }

    /// Tick, Tape and Tank share one sign-in: signing in (or out) in one does it in all.
    private func sharedSignIn() {
        guard !demo else { return }
        switch supa.adopt() {
        case .same: if !signedIn, supa.session != nil { startRows() }
        case .signedIn: friends.reset(); startRows()
        case .signedOut:
            pollTask?.cancel()
            dash = nil; schoolRow = nil; settingsRow = nil
            friends.reset(); signedIn = false
            Trips.endAll(); Snap.clear()
        }
    }

    /// The account was deleted (or its sign-in can't be renewed): back to the sign-in
    /// screen, and this phone's copy of that account goes, so nothing old is sent back up.
    private func accountGone() {
        pollTask?.cancel()
        let uid = supa.uid
        supa.forget()
        dash = nil; schoolRow = nil; settingsRow = nil
        friends.reset()
        signedIn = false
        doneBlocks = []
        undo = nil
        Trips.endAll()
        Snap.clear()
        if let uid {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("rows/\(uid)", isDirectory: true)
            try? FileManager.default.removeItem(at: dir)
        }
    }

    func sleep() {
        pollTask?.cancel()
        Task { await flushAll() }
        refreshTrips()
        Snap.write(self)
        if !demo { Snap.planRefresh() }
    }

    /// iOS woke Tick for a moment to stay fresh: new timetable, new widgets.
    func refreshQuietly() async {
        Snap.planRefresh()
        sharedSignIn()
        guard signedIn else { return }
        async let a: Void = transit.load()
        async let b: Void = pullAll()
        _ = await (a, b)
        rollover()
        await school.load(cls: schoolSettings.cls)
        refreshTrips()
        RideWatch.shared.refresh()
        Snap.write(self)
        await flushAll()
    }

    private func pullAll() async {
        guard !demo else { return }
        async let a: Void = dash?.pull() ?? ()
        async let b: Void = schoolRow?.pull() ?? ()
        async let c: Void = settingsRow?.pull() ?? ()
        _ = await (a, b, c)
    }

    private func flushAll() async {
        await dash?.flush(); await schoolRow?.flush(); await settingsRow?.flush()
    }
    func saveNow() async { await flushAll() }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard let self, !Task.isCancelled else { return }
                await self.pullAll()
                await self.school.load(cls: self.schoolSettings.cls)
                await self.friends.load(self)
                if let trip = self.currentTrip, abs(trip.pick.leave - IL.nowMin) < 75 || (IL.nowMin > trip.pick.leave && IL.nowMin < trip.pick.arrive) {
                    var codes = [trip.dir == "to" ? Transit.rhStation : Transit.hzStation]
                    if trip.dir == "to", let s = self.commute.stop { codes.append(s) }
                    await self.transit.fetchLive(codes)
                }
                self.refreshTrips()
            }
        }
    }

    // MARK: settings

    var name: String {
        let n = settingsRow?.get("name")?.string ?? ""
        return n.isEmpty ? "You" : n
    }
    func setName(_ n: String) { settingsRow?.set("name", .str(n)) }

    var commute: CommuteCfg { CommuteCfg(schoolRow?.get(CommuteCfg.key)) }
    func setCommute(_ c: CommuteCfg) { var c = c; c.setup = true; schoolRow?.set(CommuteCfg.key, c.json); RideWatch.shared.refresh() }

    var schoolSettings: School.Settings { School.Settings(schoolRow?.get(School.Settings.key)) }
    func setSchoolSettings(_ s: School.Settings) {
        let classChanged = s.cls != schoolSettings.cls
        schoolRow?.set(School.Settings.key, s.json)
        if classChanged { Task { await school.load(cls: s.cls, force: true) } }
    }

    var isSetUp: Bool { schoolSettings.cls != nil && commute.stop != nil }
    /// Chose "skip" or "I don't take the bus" during setup (synced, so other devices don't ask again).
    var setupSkipped: Bool { settingsRow?.get("tickSetupSkip")?.truthy ?? false }
    var needsSetup: Bool { !isSetUp && !setupSkipped }
    func skipSetup() { settingsRow?.set("tickSetupSkip", .bool(true)) }

    // MARK: to-dos (uid:dashboard → goals:YYYY-MM-DD = [{text, done, …}])

    struct Todo: Identifiable, Hashable {
        let id: String   // dk#index
        let dk: String
        let index: Int
        let text: String
        let done: Bool
        let at: Int?
        let carried: String?
    }

    func todos(_ dk: String) -> [Todo] {
        _ = dash?.rev
        return (dash?.get("goals:" + dk)?.array ?? []).enumerated().compactMap { i, g in
            guard let t = g["text"]?.string, !t.isEmpty else { return nil }
            return Todo(id: "\(dk)#\(i)", dk: dk, index: i, text: t, done: g["done"]?.truthy ?? false, at: IL.tm(g["at"]?.string), carried: g["carriedFrom"]?.string)
        }
    }

    private func list(_ dk: String) -> [JSON] { dash?.get("goals:" + dk)?.array ?? [] }
    private func save(_ dk: String, _ l: [JSON]) { dash?.set("goals:" + dk, .arr(l)) }

    func addTodo(_ text: String, dk: String, at: Int?) {
        var l = list(dk)
        var g: [String: JSON] = ["text": .str(text), "done": false]
        if let at { g["at"] = .str(IL.hhmm(at)) }
        l.append(.obj(g))
        save(dk, l)
        let idx = l.count - 1
        offerUndo("Added \(dk == IL.today ? "for today" : IL.whenMid(dk))") { [weak self] in
            guard let self else { return }
            var l = self.list(dk)
            if idx < l.count, l[idx]["text"]?.string == text { l.remove(at: idx); self.save(dk, l) }
        }
    }

    func toggle(_ t: Todo) {
        var l = list(t.dk)
        guard t.index < l.count else { return }
        let was = l[t.index]["done"]?.truthy ?? false
        if !was { lastDone = t.id; lastDoneAt = Date() }
        l[t.index].set("done", .bool(!was))
        save(t.dk, l)
        if !was {
            offerUndo("Done: \(t.text)") { [weak self] in
                guard let self else { return }
                var l = self.list(t.dk)
                if t.index < l.count { l[t.index].set("done", false); self.save(t.dk, l) }
            }
        } else { undo = nil }
    }

    func remove(_ t: Todo) {
        var l = list(t.dk)
        guard t.index < l.count else { return }
        let item = l.remove(at: t.index)
        save(t.dk, l)
        offerUndo("Deleted") { [weak self] in
            guard let self else { return }
            var l = self.list(t.dk)
            l.insert(item, at: min(t.index, l.count))
            self.save(t.dk, l)
        }
    }

    func move(_ t: Todo, to dk: String) {
        var l = list(t.dk)
        guard t.index < l.count else { return }
        let item = l.remove(at: t.index)
        save(t.dk, l)
        var m = list(dk); m.append(item); save(dk, m)
        offerUndo("Moved to \(IL.whenMid(dk))") { [weak self] in
            guard let self else { return }
            var m = self.list(dk)
            if let i = m.lastIndex(where: { $0["text"] == item["text"] }) { m.remove(at: i); self.save(dk, m) }
            var l = self.list(t.dk); l.insert(item, at: min(t.index, l.count)); self.save(t.dk, l)
        }
    }

    /// Unfinished to-dos from past days move to today. Past days are written as [] (never
    /// deleted: a deleted key would come straight back from the cloud).
    func rollover() {
        guard let dash, dash.ready else { return }
        let t = IL.today
        var today = list(t)
        var have = Set(today.compactMap { $0["text"]?.string })
        var changed = false
        for k in dash.data.keys.sorted() where k.hasPrefix("goals:") && String(k.dropFirst(6)) < t {
            let arr = dash.get(k)?.array ?? []
            guard !arr.isEmpty else { continue }
            for g in arr {
                guard let text = g["text"]?.string, !(g["done"]?.truthy ?? false), !have.contains(text) else { continue }
                var n = g
                n.set("done", false)
                n.set("carriedFrom", g["carriedFrom"] ?? .str(String(k.dropFirst(6))))
                n.set("at", nil)
                today.append(n)
                have.insert(text)
            }
            dash.set(k, .arr([]))
            changed = true
        }
        if changed { save(t, today) }
    }

    // MARK: tests and homework (uid:school, same lists as the website)

    struct SchoolItem: Identifiable, Hashable {
        let id: String
        let kind: String // test | hw
        let title: String
        let dk: String
        let fromCalendar: Bool
        let done: Bool
        var twins: [String] = [] // the same test listed again for another group
    }

    private func sch(_ k: String) -> [JSON] { schoolRow?.get("dashboard:school:v1:" + k)?.array ?? [] }

    func subjectName(_ id: String?) -> String {
        guard let id else { return "" }
        return sch("subjects").first { $0["id"]?.string == id }?["name"]?.string ?? ""
    }

    /// Your tests and homework plus the class calendar's tests, from `from` on.
    func schoolItems(from: String = IL.today, days: Int = 120) -> [SchoolItem] {
        _ = schoolRow?.rev
        let to = IL.add(from, days)
        var out: [SchoolItem] = []
        var ownTests: [String: [String]] = [:], linked = Set<String>()
        for t in sch("tests") where !(t["deleted"]?.truthy ?? false) {
            guard let d = t["testDate"]?.string else { continue }
            ownTests[d, default: []].append(subjectName(t["subjectId"]?.string) + " " + (t["name"]?.string ?? ""))
            if let u = t["calUid"]?.string { linked.insert(u) }
            if d >= from && d <= to {
                let name = t["name"]?.string ?? "Test"
                out.append(SchoolItem(id: t["id"]?.string ?? UUID().uuidString, kind: "test", title: name, dk: d, fromCalendar: false, done: false))
            }
        }
        for a in sch("assignments") where !(a["deleted"]?.truthy ?? false) {
            guard let d = a["dueDate"]?.string, d >= from, d <= to else { continue }
            let done = a["status"]?.string == "Done"
            let subj = subjectName(a["subjectId"]?.string)
            let title = a["title"]?.string ?? "Homework"
            out.append(SchoolItem(id: a["id"]?.string ?? UUID().uuidString, kind: "hw", title: subj.isEmpty || title.lowercased().contains(subj.lowercased()) ? title : "\(subj): \(title)", dk: d, fromCalendar: false, done: done))
        }
        let hidden = Set(schoolSettings.hidden)
        let ss = schoolSettings
        for t in school.tests where t.date >= from && t.date <= to && !hidden.contains(t.uid) && !linked.contains(t.uid) && school.isMine(t, ss) {
            let su = school.testSubject(t), title = Subjects.testTitle(t, subject: su)
            if (ownTests[t.date] ?? []).contains(where: { Self.sameTest($0, [title, su, t.title]) }) { continue }
            // the school lists one test once per group: show it once
            if let i = out.firstIndex(where: { $0.fromCalendar && $0.dk == t.date && $0.title == title }) { out[i].twins.append(t.uid); continue }
            out.append(SchoolItem(id: t.uid, kind: "test", title: title, dk: t.date, fromCalendar: true, done: false))
        }
        return out.sorted { ($0.dk, $0.kind == "test" ? 0 : 1) < ($1.dk, $1.kind == "test" ? 0 : 1) }
    }

    /// Your own "bio test" stands in for the calendar's "Biology test", but never hides a different one that day.
    private static func sameTest(_ mine: String, _ names: [String]) -> Bool {
        func bare(_ s: String) -> [String] {
            s.lowercased().components(separatedBy: CharacterSet(charactersIn: " \t\n,.:·-–")).filter { !$0.isEmpty && !SmartAdd.testWords.contains($0) }
        }
        let a = bare(mine)
        return a.isEmpty || names.contains { n in bare(n).contains { x in a.contains { $0.count > 1 && (x.hasPrefix($0) || $0.hasPrefix(x)) } } }
    }

    /// Homework from the last week that isn't done yet: it stays with today until it is.
    func lateHomework() -> [SchoolItem] {
        schoolItems(from: IL.add(IL.today, -7), days: 6).filter { $0.kind == "hw" && !$0.done }
    }
    /// What the to-do list shows: late, for today and for tomorrow, plus the one you just ticked
    /// (crossed out, so you can untick it).
    func homeworkNow() -> [SchoolItem] {
        (schoolItems(from: IL.add(IL.today, -7), days: 6) + schoolItems(from: IL.today, days: 1)).filter { $0.kind == "hw" && (!$0.done || $0.id == lastDone) }
    }

    private func subjectId(for name: String?) -> String? {
        guard let name, !name.isEmpty else { return nil }
        var subs = sch("subjects")
        let n = name.lowercased()
        if let hit = subs.first(where: { ($0["name"]?.string ?? "").lowercased().hasPrefix(n) || n.hasPrefix(($0["name"]?.string ?? "~").lowercased()) }) {
            return hit["id"]?.string
        }
        let id = Self.newId()
        subs.append(.obj(["id": .str(id), "name": .str(name), "color": "#FF9500", "hidden": false, "createdAt": .str(ISO8601DateFormatter().string(from: Date()))]))
        schoolRow?.set("dashboard:school:v1:subjects", .arr(subs))
        return id
    }

    func add(_ p: Parsed) {
        switch p.kind {
        case .todo:
            addTodo(p.title, dk: p.dk, at: p.at)
        case .test, .homework:
            let isTest = p.kind == .test
            let key = isTest ? "tests" : "assignments"
            var l = sch(key)
            let id = Self.newId()
            let sid = subjectId(for: p.subject).map { JSON.str($0) } ?? .null
            l.append(isTest
                ? .obj(["id": .str(id), "subjectId": sid, "name": .str(p.title), "type": "Test", "testDate": .str(p.dk), "studyStatus": "Not started", "importance": "Normal"])
                : .obj(["id": .str(id), "subjectId": sid, "title": .str(p.title), "type": "Homework", "dueDate": .str(p.dk), "priority": "Auto", "status": "Not started"]))
            schoolRow?.set("dashboard:school:v1:" + key, .arr(l))
            offerUndo("\(isTest ? "Test" : "Homework") added for \(IL.whenMid(p.dk))") { [weak self] in
                guard let self else { return }
                let l = self.sch(key).filter { $0["id"]?.string != id }
                self.schoolRow?.set("dashboard:school:v1:" + key, .arr(l))
            }
        }
    }

    func setHomework(_ id: String, done: Bool) {
        if done { lastDone = id; lastDoneAt = Date() }
        var l = sch("assignments")
        guard let i = l.firstIndex(where: { $0["id"]?.string == id }) else { return }
        l[i].set("status", .str(done ? "Done" : "Not started"))
        schoolRow?.set("dashboard:school:v1:assignments", .arr(l))
        if done { offerUndo("Homework done") { [weak self] in self?.setHomework(id, done: false) } }
    }

    func removeSchoolItem(_ item: SchoolItem) {
        if item.fromCalendar {
            var s = schoolSettings
            let ids = [item.id] + item.twins
            s.hidden += ids
            setSchoolSettings(s)
            offerUndo("Hidden") { [weak self] in
                guard let self else { return }
                var s = self.schoolSettings; s.hidden.removeAll { ids.contains($0) }; self.setSchoolSettings(s)
            }
            return
        }
        let key = item.kind == "test" ? "tests" : "assignments"
        let before = sch(key)
        schoolRow?.set("dashboard:school:v1:" + key, .arr(before.filter { $0["id"]?.string != item.id }))
        offerUndo("Deleted") { [weak self] in self?.schoolRow?.set("dashboard:school:v1:" + key, .arr(before)) }
    }

    nonisolated static func newId() -> String {
        String(Int(Date().timeIntervalSince1970 * 1000), radix: 36) + String(UUID().uuidString.prefix(4)).lowercased()
    }

    // MARK: trips (your choice per day: uid:school → dashboard:school:v1:tripDays)

    static let tripDaysKey = "dashboard:school:v1:tripDays"
    func tripChoice(_ dk: String, _ dir: String) -> JSON? { schoolRow?.get(Self.tripDaysKey)?[dk]?[dir] }

    func choose(_ way: Way, in plan: TripPlan) {
        var all = schoolRow?.get(Self.tripDaysKey)?.object ?? [:]
        let before = all
        var day = all[plan.dk]?.object ?? [:]
        let isSuggested = way.id == plan.ways[plan.suggested].id
        if isSuggested { day[plan.dir] = nil }
        else {
            var c: [String: JSON] = ["train": .num(Double(way.train.dep)), "at": .num((Date().timeIntervalSince1970 * 1000).rounded()),
                                     "shift": .num(Double((plan.ways.firstIndex(of: way) ?? 0) - plan.suggested))]
            if let b = way.bus { c["bus"] = .num(Double(b.at)); c["busLine"] = .str(b.line) }
            day[plan.dir] = .obj(c)
        }
        all[plan.dk] = day.isEmpty ? nil : .obj(day)
        // keep only the last few weeks
        let cutoff = IL.add(IL.today, -21)
        all = all.filter { $0.key >= cutoff }
        schoolRow?.set(Self.tripDaysKey, .obj(all))
        let what = way.bus.map { "Bus \($0.line) at \(IL.hhmm($0.at))" } ?? "Train \(IL.hhmm(way.train.dep))"
        offerUndo("Switched to \(what)") { [weak self] in self?.schoolRow?.set(Self.tripDaysKey, .obj(before)) }
        refreshTrips()
    }

    // MARK: day plan

    func dayTimes(_ dk: String) -> DayTimes? {
        if let off = commute.offUntil, dk < off { return nil }
        let s = schoolSettings
        if s.cls != nil, !school.week.isEmpty || !school.days.isEmpty { return school.dayTimes(dk, s) }
        // no timetable: the days set by hand on the website
        let wd = IL.weekday(dk)
        guard let m = commute.setup ? commute.manualDays[wd] : nil else { return nil }
        return DayTimes(start: m.start, end: m.end, by: m.by ?? m.start, lateOK: max(0, (m.by ?? m.start) - m.start), published: false)
    }

    func morning(_ dk: String) -> TripPlan? {
        guard let t = dayTimes(dk) else { return nil }
        return Planner.morning(transit, commute, dk: dk, times: t, choice: tripChoice(dk, "to"))
    }
    func afternoon(_ dk: String) -> TripPlan? {
        guard let t = dayTimes(dk) else { return nil }
        let end = afterSchool(dk, end: t.end).map { max(t.end, $0.end) } ?? t.end
        return Planner.afternoon(transit, commute, dk: dk, times: t, end: end, choice: tripChoice(dk, "home"))
    }

    func plan(_ dk: String) -> DayPlan { cached("plan" + dk) { DayPlan.build(self, dk: dk) } }

    /// Worked out once, then reused until something it's made of changes (so dragging the
    /// ruler stays smooth: it redraws up to 120 times a second).
    func cached<T>(_ key: String, _ make: () -> T) -> T {
        let now = "\(schoolRow?.rev ?? 0)|\(dash?.rev ?? 0)|\(settingsRow?.rev ?? 0)|\(transit.loaded)|\(school.fetchedAt?.timeIntervalSince1970 ?? 0)|\(school.cls ?? "")|\(IL.today)"
        if now != memoStamp { memoStamp = now; memo = [:] }
        if let v = memo[key] as? T { return v }
        let v = make()
        memo[key] = v
        return v
    }
    @ObservationIgnored private var memo: [String: Any] = [:]
    @ObservationIgnored private var memoStamp = ""

    /// The trip that matters now (for the lock screen and live times).
    var currentTrip: TripPlan? {
        let p = plan(IL.today), now = IL.nowMin
        for b in p.blocks {
            guard let tp = b.trip, !doneBlocks.contains(p.dk + "|" + b.id) else { continue }
            if now < tp.pick.arrive { return tp }
        }
        return nil
    }

    func markDone(_ b: DayPlan.Block, dk: String) {
        let k = dk + "|" + b.id
        doneBlocks.insert(k)
        offerUndo("Done: \(b.name)") { [weak self] in self?.doneBlocks.remove(k) }
        refreshTrips()
    }

    func refreshTrips() {
        guard signedIn || demo else { return }
        Trips.update(self)
        Snap.soon(self)
    }

    // MARK: undo

    struct UndoItem: Identifiable {
        let id = UUID()
        let text: String
        let run: () -> Void
    }

    func offerUndo(_ text: String, _ run: @escaping () -> Void) {
        undo = UndoItem(text: text, run: run)
        undoTask?.cancel()
        let id = undo!.id
        undoTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, self?.undo?.id == id else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.undo = nil }
        }
    }

    func runUndo() {
        guard let u = undo else { return }
        u.run()
        undo = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: demo (launch with -demo YES: sample data, nothing saved)

    private func startDemo() {
        doneBlocks = []
        let t = IL.today, tm = IL.add(t, 1)
        dash = CloudRow(area: "dashboard", supa: nil, demo: [
            "goals:" + t: .arr([
                .obj(["text": "Text Dan about the servo", "done": false]),
                .obj(["text": "Charge laptop for FRC", "done": true]),
                .obj(["text": "Return the library book", "done": false, "carriedFrom": .str(IL.add(t, -2))]),
                .obj(["text": "Ask mom about Friday", "done": false]),
                .obj(["text": "Coding: finish the Arduino timer", "done": false, "at": "20:30"]),
                .obj(["text": "Order the new soldering tip", "done": false])
            ]),
            "goals:" + tm: .arr([.obj(["text": "Bio worksheet", "done": false])])
        ])
        let wd = (0...6).map { IL.add(t, $0) }
        schoolRow = CloudRow(area: "school", supa: nil, demo: [
            CommuteCfg.key: .obj(["setup": true, "legs": .obj(["walk1": 3, "buffer": 5]), "home": .obj(["lines": .arr(["71", "72", "73", "74"]), "stop": "32656"])]),
            School.Settings.key: .obj(["cls": "11-3", "trip": true, "lateMin": 15, "lateAll": false, "mine": .arr(["מתמטיקה", "מדעי המחשב"])]),
            "dashboard:school:v1:subjects": .arr([.obj(["id": "m", "name": "Math"])]),
            "dashboard:school:v1:tests": .arr([.obj(["id": "t1", "subjectId": "m", "name": "Math test", "testDate": .str(wd.first { IL.weekday($0) == 4 && $0 > t } ?? IL.add(t, 3))])]),
            "dashboard:school:v1:assignments": .arr([.obj(["id": "a1", "subjectId": "m", "title": "Worksheet 4", "dueDate": .str(IL.add(t, 2)), "status": "Not started"])]
                + (UserDefaults.standard.bool(forKey: "late") ? [.obj(["id": "a0", "title": "History essay", "dueDate": .str(IL.add(t, -1)), "status": "Not started"])] : []))
        ])
        settingsRow = CloudRow(area: "settings", supa: nil, demo: ["name": "Sam", "shareTrip": true, RideWatch.key: .bool(UserDefaults.standard.bool(forKey: "autoRide")),
            Routine.key: .arr([
                .obj(["id": "r1", "name": "Volleyball practice", "days": .arr([0, 2]), "start": "20:00", "end": "21:30", "on": true]),
                .obj(["id": "r2", "name": "FRC", "days": .arr([2]), "start": "14:40", "end": "17:40", "on": true]),
                .obj(["id": "r3", "name": "Gym", "days": .arr([1, 3, 4]), "start": "16:30", "end": "17:45", "on": false])
            ])])
        friends.startDemo()
        if UserDefaults.standard.bool(forKey: "demoNew") {
            // -demoNew YES: a brand-new account (empty), to test the first-open questions
            dash = CloudRow(area: "dashboard", supa: nil, demo: [:])
            schoolRow = CloudRow(area: "school", supa: nil, demo: [:])
                    settingsRow = CloudRow(area: "settings", supa: nil, demo: ["name": "Sam"])
            friends.markEmptyDemo()
        }
    }
}
