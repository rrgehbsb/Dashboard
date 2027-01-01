import AVFoundation
import BackgroundTasks
import SwiftUI
import UserNotifications
import WidgetKit

/// Tape's state: your lessons, the timetable they're filed by, and your homework and tests
/// (the same lists Tick shows).
@MainActor @Observable
final class TapeModel: Base, KnowsSchool {
    static let shared = TapeModel()
    let school = School()
    let tapes = Tapes()
    let deck = Deck()
    var rec: Rec { .shared }
    var youOpen = false
    /// The tape that's on the page you're looking at (the small player hides there).
    var here: String?
    /// A recording being added (0 to 1).
    private(set) var adding: Double?
    /// Lessons Claude is reading right now.
    private(set) var reading: Set<String> = []
    private(set) var brainTrouble: String?
    /// Why Claude didn't read a lesson, by lesson (shown on its page, with Try again).
    private(set) var missed: [String: String] = [:]
    @ObservationIgnored private let presses = DispatchQueue(label: "tape.press", qos: .utility)
    @ObservationIgnored private var recovered = false

    override var areas: [String] { ["school", "settings", "tape-exams"] }

    override func started() {
        tapes.open(self)
        deck.silent = demo
        deck.file = { [tapes] id in
            let u = tapes.sound(id)
            return FileManager.default.fileExists(atPath: u.path) ? u : nil
        }
        deck.name = { [weak self] id in
            guard let l = self?.tapes.all[id] else { return ("Lesson", "") }
            return (l.title.isEmpty ? l.name : l.title, l.title.isEmpty ? IL.when(l.dk) : "\(l.name), \(IL.whenMid(l.dk))")
        }
        deck.onHeard = { [weak self] id in self?.tapes.change(id) { $0.heard = true } }
        deck.onTurn = { [weak self] in if let self { TapeSnap.soon(self) } }
        if demo { Sample.fill(self) }
        Task { await school.load(cls: schoolSettings.cls) }
        UIDevice.current.isBatteryMonitoringEnabled = true
        if plug == nil {
            plug = NotificationCenter.default.addObserver(forName: UIDevice.batteryStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { if self.charging { self.again() } else { self.hush() } } }
            }
        }
    }
    override func stopped() {
        deck.close()
        hush()
        if rec.running { rec.stop() }
        tapes.close()
        TapeSnap.clear()
    }
    override func pulled() async {
        guard signedIn || demo else { return }
        if !demo { await school.load(cls: schoolSettings.cls) }
        await tapes.sync()
        await recover()
        await think()
        Live.plan(self)
        TapeSnap.soon(self)
        again()
    }

    /// Woken from outside (Shortcuts, Siri, the lock screen): wait for this phone's copy of the
    /// timetable, or the very first time for the school's own.
    func ready() async {
        guard !demo, let cls = schoolSettings.cls, school.week.isEmpty else { return }
        Task { await school.load(cls: cls) }
        for _ in 0..<40 where school.week.isEmpty { try? await Task.sleep(nanoseconds: 200_000_000) }
    }
    /// At night, on its own: finish what's left and let Claude read what it couldn't at school.
    static let later = "io.github.rrgehbsb.tape.process"
    func planLater() {
        planAgain()
        guard signedIn, !demo, !rec.running, !tapes.leftovers().isEmpty || (reader == .api && brainTrouble == nil && tapes.list.contains { $0.unread }) else { return }
        let r = BGProcessingTaskRequest(identifier: Self.later)
        r.requiresNetworkConnectivity = true
        try? BGTaskScheduler.shared.submit(r)
    }
    func catchUp() async {
        guard signedIn, !demo else { return }
        await ready(); await pull(); await pulled(); await flush()
    }

    // MARK: school

    var schoolSettings: School.Settings { School.Settings(row("school")?.get(School.Settings.key)) }
    func setSchoolSettings(_ s: School.Settings) {
        row("school")?.set(School.Settings.key, s.json)
        Task { await school.load(cls: s.cls); Live.plan(self) }
    }
    /// The lessons that can be taped on a day.
    func slots(_ dk: String) -> [Slot] {
        if demo, let s = Sample.slots[IL.weekday(dk)] { return s.filter { !skip.contains($0.subject) } }
        return Slot.day(school, schoolSettings, dk, skip: skip)
    }
    /// Every subject you have in a week.
    var subjects: [String] {
        if demo { return Array(Set(Sample.slots.values.flatMap { $0.map(\.subject) })).sorted { Subjects.name($0) < Subjects.name($1) } }
        var out = Set<String>()
        for i in 0..<7 { for p in school.lessons(IL.add(IL.today, i), schoolSettings).periods { for it in p.items { out.insert(School.norm(it.subject)) } } }
        out.formUnion(tapes.list.map(\.subject))
        out.remove("")
        return out.sorted { Subjects.name($0) < Subjects.name($1) }
    }
    /// Subjects that are never taped (PE, unless you say otherwise).
    var skip: Set<String> {
        guard let a = row("settings")?.get("tapeSkip")?.array else { return ["חינוך גופני"] }
        return Set(a.compactMap(\.string))
    }
    func setSkip(_ s: String, _ on: Bool) {
        var k = skip
        if on { k.insert(s) } else { k.remove(s) }
        row("settings")?.set("tapeSkip", .arr(k.sorted().map { .str($0) }))
        Live.plan(self)
    }
    /// "Record today?" on the lock screen before school.
    var offers: Bool { row("settings")?.get("tapeOffer")?.bool ?? true }
    func setOffers(_ v: Bool) { row("settings")?.set("tapeOffer", .bool(v)); Live.plan(self) }

    /// The next day you have this subject, after `dk`.
    func nextLesson(_ subject: String, after dk: String) -> String? {
        (1...21).lazy.map { IL.add(dk, $0) }.first { d in
            if self.demo { return Sample.slots[IL.weekday(d)]?.contains { $0.subject == subject } ?? false }
            return self.school.holiday(d) == nil && self.school.lessons(d, self.schoolSettings).periods.contains { $0.status != "cancelled" && $0.items.contains { School.norm($0.subject) == subject } }
        }
    }
    /// The next test in a subject: your own list first, then the school's calendar.
    func nextTest(_ subject: String) -> String? {
        let t = IL.today
        let mine = sch("tests").filter { !($0["deleted"]?.truthy ?? false) && Subjects.name(subject) == subjectName($0["subjectId"]?.string) }.compactMap { $0["testDate"]?.string }
        let cal = school.tests.filter { school.isMine($0, schoolSettings) && School.norm(school.testSubject($0)) == subject }.map(\.date)
        return (mine + cal).filter { $0 >= t }.min()
    }
    func lastTest(_ subject: String) -> String? {
        if demo { return nil }
        let t = IL.today
        let mine = sch("tests").filter { Subjects.name(subject) == subjectName($0["subjectId"]?.string) }.compactMap { $0["testDate"]?.string }
        let cal = school.tests.filter { school.isMine($0, schoolSettings) && School.norm(school.testSubject($0)) == subject }.map(\.date)
        return (mine + cal).filter { $0 < t }.max()
    }

    // MARK: after the bell

    /// The words are there: choose the short version, press the sound, let Claude read it.
    func finish(_ lesson: Lesson, _ lines: [Line]) async {
        let id = lesson.id
        tapes.setLines(id, lines)
        let marks = lesson.marks, secs = lesson.seconds
        let cut = await Task.detached(priority: .utility) { Cut.pick(lines, marks: marks, seconds: secs) }.value
        tapes.change(id) { $0.cut = cut; $0.state = .written }
        await press(id)
        await think(id)
        TapeSnap.soon(self)
        again()
    }

    // MARK: a second listen, while the phone charges

    static let night = "io.github.rrgehbsb.tape.again"
    @ObservationIgnored private var plug: NSObjectProtocol?
    @ObservationIgnored private var halt: Halt?
    @ObservationIgnored private var relisten: Task<Void, Never>?
    @ObservationIgnored private let ears = DispatchQueue(label: "tape.again", qos: .utility)
    private var charging: Bool { [.charging, .full].contains(UIDevice.current.batteryState) || UserDefaults.standard.bool(forKey: "again") }
    /// Lessons of the last two weeks that were only heard once.
    private var once: [Lesson] {
        let from = IL.add(IL.today, -14)
        return tapes.list.filter { $0.state == .written && $0.ears == nil && $0.seconds >= 20 && $0.dk >= from && tapes.here.contains($0.id) }
    }
    /// A recording starts, the cable comes out: stop. What's heard so far is kept for next time.
    func hush() { halt?.on = true }
    private func again() { Task { await listenAgain() } }

    /// Hears each lesson more times and keeps the words most of them agree on (see Again).
    func listenAgain(night: Bool = false) async {
        while let t = relisten {
            let stopped = halt?.on == true
            await t.value
            if !stopped { return } // it was already being done
        }
        guard signedIn, !demo, !rec.running, night || charging, !once.isEmpty else { return }
        let h = Halt()
        halt = h
        let t = Task { await hearAll(h); relisten = nil; halt = nil }
        relisten = t
        await t.value
    }
    private func hearAll(_ h: Halt) async {
        for l in once {
            guard !h.on, !rec.running else { return }
            let u = tapes.sound(l.id), half = tapes.passes(l.id)
            let heard: [Ear.Word]? = await withCheckedContinuation { c in ears.async { c.resume(returning: Again.hear(u, half: half) { h.on }) } }
            guard !h.on else { return }
            guard let now = tapes.all[l.id], !now.gone else { continue }
            let old = tapes.lines(l.id), new = Ear.lines(heard ?? [])
            func size(_ x: [Line]) -> Int { x.reduce(0) { $0 + $1.s.split(separator: " ").count } }
            // never swap a good text for one that lost a part
            if !new.isEmpty, size(new) * 5 >= size(old) * 4 {
                var cut = now.notes == nil ? [] : Again.move(now.cut, from: old, to: new)
                if cut.isEmpty {
                    let marks = now.marks, secs = now.seconds
                    cut = await Task.detached(priority: .utility) { Cut.pick(new, marks: marks, seconds: secs) }.value
                }
                tapes.setLines(l.id, new)
                tapes.change(l.id) { $0.cut = cut; $0.ears = Again.starts.count }
            } else { tapes.change(l.id) { $0.ears = 1 } }
            try? FileManager.default.removeItem(at: half)
        }
    }
    /// The rest at night, on its own, when the phone is on the charger.
    func planAgain() {
        guard signedIn, !demo, !rec.running, !once.isEmpty else { return }
        let r = BGProcessingTaskRequest(identifier: Self.night)
        r.requiresExternalPower = true
        try? BGTaskScheduler.shared.submit(r)
    }
    func nightListen() async {
        guard signedIn, !demo else { return }
        await listenAgain(night: true)
        planAgain()
    }
    private func press(_ id: String) async {
        let raw = tapes.raw(id), to = tapes.sound(id)
        guard FileManager.default.fileExists(atPath: raw.path) else { return }
        let ok = await withCheckedContinuation { c in presses.async { c.resume(returning: (try? Spool.press(raw, to: to)) != nil) } }
        if ok { tapes.arrived(id) }
    }

    /// A tape left behind by a crash or an empty battery: finish it now.
    private func recover() async {
        guard !recovered, !rec.running, !demo else { return }
        recovered = true
        for l in tapes.leftovers() {
            let u = tapes.raw(l.id)
            if l.state == .recording || tapes.lines(l.id).isEmpty {
                let r = await rec.pipe.write(u, raw: true) { _ in }
                guard r.seconds >= 20 else { tapes.drop(l.id); continue }
                var x = l
                x.seconds = r.seconds; x.levels = r.levels; x.state = .taped
                tapes.put(x)
                await finish(x, r.lines)
            } else { await press(l.id) }
        }
        rec.pipe.rest()
    }

    /// Add a recording you already have (Voice Memos → share → Tape). Filed by when it was made.
    func add(_ url: URL) async {
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        guard adding == nil, signedIn || demo else { return }
        adding = 0
        defer { adding = nil }
        let made = (try? await AVURLAsset(url: url).load(.creationDate)?.load(.dateValue)) ?? (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
        let dk = IL.dk(made), m = IL.minutes(made)
        var l = Lesson(id: Lesson.newId(dk, m), dk: dk, start: m)
        if let s = slots(dk).first(where: { m >= $0.start - 10 && m < $0.end - 5 }) { l.subject = s.subject; l.teacher = s.teacher }
        let own = tapes.dir.appendingPathComponent("adding-" + l.id + "." + url.pathExtension)
        do { try FileManager.default.copyItem(at: url, to: own) } catch { return }
        defer { try? FileManager.default.removeItem(at: own) }
        let r = await rec.pipe.write(own, raw: false) { [weak self] p in MainActor.assumeIsolated { self?.adding = p } }
        guard r.seconds > 20, Self.convert(own, tapes.raw(l.id)) else { return }
        l.seconds = r.seconds; l.levels = r.levels; l.state = .taped
        tapes.put(l)
        await finish(l, r.lines)
        if !rec.running { rec.pipe.rest() }
    }
    /// Any sound file → our plain one (then it goes the same way as a taped lesson).
    private nonisolated static func convert(_ from: URL, _ to: URL) -> Bool {
        guard let f = try? AVAudioFile(forReading: from), let s = try? Spool(to),
              let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(Ear.rate), channels: 1, interleaved: false),
              let conv = AVAudioConverter(from: f.processingFormat, to: fmt) else { return false }
        var end = false
        while !end, let o = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(Ear.rate * 10)) {
            conv.convert(to: o, error: nil) { want, st in
                guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: want), (try? f.read(into: b, frameCount: want)) != nil, b.frameLength > 0 else { st.pointee = .endOfStream; end = true; return nil }
                st.pointee = .haveData; return b
            }
            guard o.frameLength > 0, let p = o.floatChannelData?[0] else { break }
            s.write(Array(UnsafeBufferPointer(start: p, count: Int(o.frameLength))))
        }
        s.close()
        return s.samples > 0
    }

    // MARK: what Claude found

    enum Reader: String { case api, mine } // Claude on the server, or your own Claude through the link
    var reader: Reader { Reader(rawValue: row("settings")?.get("tapeReader")?.string ?? "") ?? .api }
    func setReader(_ r: Reader) { row("settings")?.set("tapeReader", .str(r.rawValue)); if r == .api { brainTrouble = nil; Task { await think() } } }

    /// Every lesson of the last two weeks that nobody has read yet.
    private func think() async {
        guard !demo, reader == .api else { await take(); return }
        for l in tapes.list where l.unread { await think(l.id) }
        await take()
    }
    private func think(_ id: String) async {
        guard !demo, reader == .api, brainTrouble == nil, !reading.contains(id), let l = tapes.all[id], l.unread, tapes.lines(id).count > 20 else { return }
        reading.insert(id)
        missed[id] = nil
        defer { reading.remove(id) }
        await tapes.sync()                       // the words go up first
        await row(Tapes.area(l.dk))?.flush()
        do {
            let a = nextLesson(l.subject, after: l.dk), b = a.flatMap { nextLesson(l.subject, after: $0) }
            let r = try await Brain.read(id, dk: l.dk, next: [a, b].compactMap { $0 }, supa)
            tapes.change(id) { $0.notes = r.notes; if !r.cut.isEmpty { $0.cut = r.cut } }
            await take()
            UserDefaults.standard.removeObject(forKey: "tape.why")
        } catch let e as Brain.Trouble { miss(id, e.text, e.detail); if e.stop { brainTrouble = e.text } }
        catch { miss(id, "Claude couldn’t be reached. Check your connection.", "\((error as NSError).domain) \((error as NSError).code)") }
    }
    private func miss(_ id: String, _ text: String, _ detail: String) {
        missed[id] = text
        UserDefaults.standard.set("\(IL.hhmm(IL.nowMin)) \(id): \(text) [\(detail)]", forKey: "tape.why") // to find out later what went wrong
    }
    func readNow(_ id: String) { brainTrouble = nil; missed[id] = nil; Task { await think(id) } }

    /// Homework and tests Claude heard go into your lists by themselves (Undo, or untick them).
    private func take() async {
        for l in tapes.list where l.dk >= IL.add(IL.today, -14) {
            guard let n = l.notes else { continue }
            for (i, a) in n.homework.enumerated() where a.tick == nil { put(l, "homework", i, on: true) }
            for (i, a) in n.tests.enumerated() where a.tick == nil && a.dk != nil { put(l, "tests", i, on: true) }
        }
    }
    func due(_ l: Lesson, _ a: Notes.Ask) -> String { a.dk ?? nextLesson(l.subject, after: l.dk) ?? IL.add(l.dk, 7) }

    /// Puts one in Tick, or takes it out ("-" remembers that you didn't want it).
    func put(_ l: Lesson, _ kind: String, _ i: Int, on: Bool) {
        guard let n = tapes.all[l.id]?.notes, let a = (kind == "homework" ? n.homework : n.tests)[safe: i] else { return }
        let key = "dashboard:school:v1:" + (kind == "homework" ? "assignments" : "tests"), id = "tp-\(l.id)-\(kind.prefix(1))\(i)"
        var list = row("school")?.get(key)?.array ?? []
        if on {
            guard !list.contains(where: { $0["id"]?.string == id }) else { return }
            let sid = subjectId(l.subject).map { JSON.str($0) } ?? .null, dk = due(l, a)
            // the same test is already in your list (or the school's calendar): no second one
            if kind == "tests", nextTest(l.subject) == dk || sch("tests").contains(where: { $0["testDate"]?.string == dk && $0["subjectId"] == sid }) { mark(l.id, kind, i, "="); return }
            list.append(kind == "homework"
                ? .obj(["id": .str(id), "subjectId": sid, "title": .str(a.text), "type": "Homework", "dueDate": .str(dk), "priority": "Auto", "status": "Not started", "tape": .str(l.id)])
                : .obj(["id": .str(id), "subjectId": sid, "name": .str("\(l.name) test"), "type": "Test", "testDate": .str(dk), "studyStatus": "Not started", "importance": "Normal", "tape": .str(l.id)]))
        } else { list.removeAll { $0["id"]?.string == id } }
        row("school")?.set(key, .arr(list))
        mark(l.id, kind, i, on ? id : "-")
    }
    private func mark(_ id: String, _ kind: String, _ i: Int, _ v: String) {
        tapes.change(id) { l in if kind == "homework" { l.notes?.homework[i].tick = v } else { l.notes?.tests[i].tick = v } }
    }

    private func sch(_ k: String) -> [JSON] { row("school")?.get("dashboard:school:v1:" + k)?.array ?? [] }
    private func subjectName(_ id: String?) -> String { id.flatMap { i in sch("subjects").first { $0["id"]?.string == i }?["name"]?.string } ?? "" }
    private func subjectId(_ he: String) -> String? {
        guard !he.isEmpty else { return nil }
        let name = Subjects.name(he), n = name.lowercased()
        var subs = sch("subjects")
        if let hit = subs.first(where: { ($0["name"]?.string ?? "").lowercased() == n || $0["name"]?.string == he }) { return hit["id"]?.string }
        let id = Self.newId()
        subs.append(.obj(["id": .str(id), "name": .str(name), "color": "#FF9500", "hidden": false, "createdAt": .str(ISO8601DateFormatter().string(from: Date()))]))
        row("school")?.set("dashboard:school:v1:subjects", .arr(subs))
        return id
    }

    // MARK: lessons you change

    func rename(_ id: String, _ subject: String) { tapes.change(id) { $0.subject = subject; $0.teacher = "" } }
    func remove(_ id: String) {
        if deck.reel?.stops.contains(where: { $0.id == id }) ?? false { deck.close() }
        tapes.change(id) { $0.gone = true }
        offerUndo("Lesson deleted") { [weak self] in self?.tapes.change(id) { $0.gone = false } }
    }

    // MARK: what can play

    func short(_ l: Lesson) -> [ClosedRange<Double>] {
        let k = l.kept(tapes.lines(l.id))
        return k.isEmpty ? [0...max(1, l.seconds)] : k
    }
    func reel(day dk: String) -> Reel {
        var r = Reel("day:" + dk, IL.when(dk))
        for l in tapes.on(dk) where l.state == .written { r.add(l.id, short(l)) }
        return r
    }
    func reel(_ l: Lesson, whole: Bool = false) -> Reel {
        var r = Reel((whole ? "whole:" : "lesson:") + l.id, l.name)
        r.add(l.id, whole ? [0...max(1, l.seconds)] : short(l))
        return r
    }
    /// Everything said since the last test in a subject, in short.
    func reel(subject s: String) -> Reel {
        var r = Reel("subject:" + s, Subjects.name(s))
        for l in lessons(for: s).reversed() { r.add(l.id, short(l)) }
        return r
    }
    /// The lessons the next test is about.
    func lessons(for subject: String) -> [Lesson] {
        let all = tapes.of(subject).filter { $0.state == .written }
        if let last = lastTest(subject), case let l = all.filter({ $0.dk > last }), !l.isEmpty { return l }
        return Array(all.prefix(24))
    }

    // MARK: the end of the school day

    func dayDone() {
        TapeSnap.soon(self)
        let r = reel(day: IL.today)
        guard !demo, r.length > 60, UserDefaults.standard.string(forKey: "tape.told") != IL.today else { return }
        UserDefaults.standard.set(IL.today, forKey: "tape.told")
        let c = UNMutableNotificationContent()
        let hw = tapes.on(IL.today).flatMap { $0.notes?.homework ?? [] }.count
        c.title = "Today in \(max(1, Int((r.length / 60).rounded()))) minutes"
        c.body = hw == 0 ? "\(r.stops.count) lessons, in your teachers’ own words." : "\(r.stops.count) lessons. \(hw) homework, already in Tick."
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "day", content: c, trigger: nil))
    }

    // MARK: practice tests

    private(set) var writing: String? // the subject a test is being written for
    var exams: [Exam] {
        _ = row("tape-exams")?.rev
        return (row("tape-exams")?.data ?? [:]).filter { !$0.key.hasPrefix("_") }.compactMap { try? JSONDecoder().decode(Exam.self, from: $0.value.data) }.filter { !$0.gone }.sorted { $0.made > $1.made }
    }
    func writeExam(_ subject: String) async -> Exam? {
        guard writing == nil else { return nil }
        writing = subject
        defer { writing = nil }
        if demo { try? await Task.sleep(nanoseconds: 2_500_000_000); return exams.first { $0.subject == subject } ?? exams.first }
        do {
            await tapes.sync()
            let e = try await Brain.exam(subject, lessons(for: subject).map(\.id), supa)
            if let j = (try? JSONEncoder().encode(e)).flatMap(JSON.parse) { row("tape-exams")?.set(e.id, j) }
            return e
        } catch let e as Brain.Trouble { brainTrouble = e.text } catch { brainTrouble = "No connection. Try again in a moment." }
        return nil
    }
    func removeExam(_ e: Exam) {
        guard let j = row("tape-exams")?.get(e.id) else { return }
        var g = j; g.set("gone", true)
        row("tape-exams")?.set(e.id, g)
        offerUndo("Test deleted") { [weak self] in self?.row("tape-exams")?.set(e.id, j) }
    }
    func forgetTrouble() { brainTrouble = nil }
}

extension Lesson {
    /// Written down, long enough, and Claude hasn't read it yet.
    @MainActor var unread: Bool { state == .written && notes == nil && !gone && seconds > 240 && dk >= IL.add(IL.today, -14) }
}
extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }
