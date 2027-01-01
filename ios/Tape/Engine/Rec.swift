import AVFoundation
import Observation
import SwiftUI
import UIKit

/// Tapes a lesson, or your whole school day: it follows the timetable by itself, starts a new
/// tape at every lesson, throws the breaks away and stops after the last one.
@MainActor @Observable
final class Rec {
    static let shared = Rec()
    enum Phase: Equatable { case off, waiting, on, paused }

    private(set) var phase = Phase.off
    private(set) var lesson: Lesson?       // on tape now
    private(set) var slot: Slot?           // its place in the timetable
    private(set) var next: Slot?           // what it's waiting for
    private(set) var wholeDay = false
    private(set) var seconds = 0.0
    private(set) var said: [Line] = []     // sentences that are finished
    private(set) var saying: [Line] = []   // being said right now
    private(set) var wave: [UInt8] = []    // the last quarter-seconds, for the moving marks
    private(set) var waveAt = Date()
    /// Lessons still being written down after the bell.
    private(set) var finishing = 0
    var trouble: String?

    @ObservationIgnored let pipe = Pipe()
    @ObservationIgnored private weak var model: TapeModel?
    @ObservationIgnored private var source: SoundSource?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var slots: [Slot] = []
    @ObservationIgnored private var skipped: Set<Int> = [] // lessons you said no to today (by start)
    @ObservationIgnored private var until: Double?
    @ObservationIgnored private var beats = 0
    @ObservationIgnored private var dropped: Set<String> = []            // "not this one"
    @ObservationIgnored private var bin: [String: (Lesson, [Line])] = [:] // …kept until Undo is gone
    @ObservationIgnored private var bg = UIBackgroundTaskIdentifier.invalid

    private init() {
        pipe.onWave = { [weak self] b, t in
            guard let self, self.lesson != nil else { return }
            self.wave.append(b)
            if self.wave.count > 240 { self.wave.removeFirst(self.wave.count - 240) }
            self.waveAt = Date()
            self.seconds = t
        }
        pipe.onWords = { [weak self] a, b in
            guard let self, self.lesson != nil else { return }
            self.said = a; self.saying = b
        }
    }

    var running: Bool { phase != .off }
    /// Tape is open on the screen: the words come as they're said.
    func look(_ on: Bool) { pipe.look(on) }

    // MARK: start and stop

    /// Says in one sentence what happened (Siri reads it out).
    @discardableResult
    func start(day: Bool, _ m: TapeModel) async -> String {
        model = m
        trouble = nil
        guard m.signedIn || m.demo else { return "Open Tape and sign in first." }
        guard await Self.allowed() else { return say("Tape needs the microphone. Open Tape once and allow it.") }
        await m.ready()
        slots = m.slots(IL.today)
        let now = IL.nowSec / 60
        if day {
            guard let last = slots.last else { return m.schoolSettings.cls == nil ? "Pick your class in Tape first." : "No lessons to tape today." }
            guard now < Double(last.end) else { return "School’s over for today." }
        }
        if phase == .off {
            let s = Self.testFeed() ?? Mic()
            s.onSound = { [pipe] in pipe.take($0) }
            s.onTrouble = { [weak self] bad in Task { @MainActor in self?.interrupted(bad) } }
            do { try s.start() } catch { return say("The microphone is busy. Try again in a moment.") }
            source = s
            m.hush()
            skipped = []
            phase = .waiting
            run()
        }
        if day { wholeDay = true } else if lesson == nil {
            let s = slots.first { now >= Double($0.start) - 3 && now < Double($0.end) }
            until = s.map { Double($0.end + 2) }
            begin(s)
        }
        step()
        show()
        if let l = lesson { return "Taping \(l.subject.isEmpty ? "now" : l.name)." }
        if let n = next { return "Ready. \(Subjects.name(n.subject)) starts at \(IL.hhmm(n.start))." }
        return "Ready."
    }
    private func say(_ s: String) -> String { trouble = s; return s }

    static func allowed() async -> Bool {
        if UserDefaults.standard.string(forKey: "feed") != nil { return true }
        if AVAudioApplication.shared.recordPermission == .granted { return true }
        guard UIApplication.shared.applicationState == .active else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
    static var denied: Bool { AVAudioApplication.shared.recordPermission == .denied }
    private static func testFeed() -> SoundSource? {
        guard let p = UserDefaults.standard.string(forKey: "feed") else { return nil }
        return Feed(p, speed: max(1, UserDefaults.standard.double(forKey: "fakeSpeed")))
    }

    /// Everything stops: this lesson is kept, the rest of the day isn't taped.
    func stop() {
        close()
        clock?.cancel(); clock = nil
        source?.stop(); source = nil
        wholeDay = false; until = nil; next = nil; slot = nil
        phase = .off
        Live.end()
        if finishing > 0 { stayAwake() } else { pipe.rest() }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Not this one: the tape is thrown away (after a few seconds of Undo), the next lesson
    /// starts by itself.
    func skip() {
        guard let l = lesson else { return }
        if let s = slot { skipped.insert(s.start) }
        dropped.insert(l.id)
        close()
        if wholeDay { step(); show() } else { stop() }
        model?.offerUndo("\(l.name) isn’t kept") { [weak self] in self?.bringBack(l.id) }
    }
    private func bringBack(_ id: String) {
        dropped.remove(id)
        guard let (x, lines) = bin.removeValue(forKey: id), let m = model else { return }
        m.tapes.put(x)
        Task { await m.finish(x, lines) }
    }
    /// The whole day, or only this lesson.
    func setDay(_ on: Bool) {
        guard phase != .off else { return }
        wholeDay = on
        if !on, let s = slot { until = Double(s.end + 2) }
        if !on, lesson == nil { stop() } else { step(); show() }
    }

    /// "This is on the test."
    func mark() {
        guard var l = lesson else { return }
        l.marks.append(seconds)
        lesson = l
        model?.tapes.put(l)
        Buzz.done()
        show()
    }
    func unmark() { guard var l = lesson, !l.marks.isEmpty else { return }; l.marks.removeLast(); lesson = l; model?.tapes.put(l); show() }

    // MARK: following the timetable

    private func run() {
        clock?.cancel()
        let every = 1 / max(1, UserDefaults.standard.double(forKey: "fakeSpeed"))
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(max(0.1, every) * 1e9))
                guard !Task.isCancelled else { return }
                self?.step()
            }
        }
    }
    /// The teacher often says the homework as the bell rings: two more minutes, if nothing else starts.
    private func end(_ s: Slot) -> Double {
        let after = slots.first { $0.start >= s.end }?.start ?? 9999
        return Double(min(s.end + 2, max(s.end, after)))
    }
    private func step() {
        guard phase != .off else { return }
        let now = IL.nowSec / 60
        beats += 1
        if wholeDay {
            if beats % 60 == 0, let m = model { follow(m) }
            let s = slots.first { now >= Double($0.start) && now < end($0) && !skipped.contains($0.start) }
            if let s {
                if slot?.start != s.start || lesson == nil { close(); begin(s) } else if slot != s { slot = s; rename(s) }
            } else {
                if lesson != nil, slot != nil || until.map({ now >= $0 }) ?? false { close() }
                let n = slots.first { Double($0.start) > now }
                if n == nil, lesson == nil { stop(); return }
                if next != n { next = n; show() }
            }
            next = slots.first { Double($0.start) > now }
        } else if let u = until, now >= u { stop() }
    }

    /// The school changes a lesson during the day: the tape follows.
    private func follow(_ m: TapeModel) {
        if beats % 600 == 0 { Task { await m.school.load(cls: m.schoolSettings.cls) } }
        let f = m.slots(IL.today)
        if !f.isEmpty { slots = f }
    }
    private func rename(_ s: Slot) {
        guard var l = lesson, l.subject != s.subject || l.teacher != s.teacher else { return show() }
        l.subject = s.subject; l.teacher = s.teacher
        lesson = l
        model?.tapes.put(l)
        show()
    }

    private func begin(_ s: Slot?) {
        guard let m = model else { return }
        var l = Lesson(id: Lesson.newId(IL.today, IL.nowMin), dk: IL.today, start: IL.nowMin)
        if let s { l.subject = s.subject; l.teacher = s.teacher }
        do { try pipe.open(m.tapes.raw(l.id)) } catch { trouble = "This phone is out of space."; stop(); return }
        source?.turn()
        lesson = l; slot = s
        seconds = 0; said = []; saying = []; wave = []
        phase = .on
        m.tapes.put(l)
        show()
    }

    private func close() {
        guard let l = lesson, let m = model else { return }
        lesson = nil; slot = nil; until = nil
        if phase == .on { phase = .waiting }
        finishing += 1
        pipe.close { t, lv, w in Task { @MainActor in await Self.shared.wrap(l, t, lv, w, m) } }
    }

    private func wrap(_ l: Lesson, _ t: Double, _ lv: Data, _ lines: [Line], _ m: TapeModel) async {
        defer { finishing -= 1; if phase == .off, finishing == 0 { pipe.rest(); letSleep(); m.dayDone() } }
        guard t >= 20 else { m.tapes.drop(l.id); return }
        var x = l
        x.seconds = t; x.levels = lv; x.state = .taped
        if dropped.contains(l.id) {
            bin[l.id] = (x, lines)
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if dropped.remove(l.id) != nil { bin[l.id] = nil; m.tapes.drop(l.id) }
            return
        }
        m.tapes.put(x)
        await m.finish(x, lines)
    }

    // MARK: calls, battery, the lock screen

    private func interrupted(_ bad: Bool) {
        if bad { if phase == .on { phase = .paused } } else if phase == .paused { phase = lesson == nil ? .waiting : .on }
        show()
    }
    private func show() { Live.show(self) }
    private func stayAwake() { guard bg == .invalid else { return }; bg = UIApplication.shared.beginBackgroundTask { [weak self] in self?.letSleep() } }
    private func letSleep() { if bg != .invalid { UIApplication.shared.endBackgroundTask(bg); bg = .invalid } }

    /// Sample data for the demo screens (nothing is recorded).
    func pretend(_ l: Lesson, _ s: Slot?, _ words: [Line], _ t: Double, _ w: [UInt8]) {
        lesson = l; slot = s; said = words; seconds = t; phase = .on; wholeDay = true; wave = w
        next = s.flatMap { x in Sample.slots[IL.weekday(IL.today)]?.first { $0.start >= x.end } }
        waveAt = Date().addingTimeInterval(-0.25)
    }
    func pretendWave(_ b: UInt8, _ t: Double, _ a: [Line], _ now: [Line]) {
        wave.append(b); if wave.count > 240 { wave.removeFirst() }
        waveAt = Date(); seconds = t; said = a; saying = now
    }
}
