import Foundation
import Observation

/// All your lessons. On the phone: the sound, the words and what came out of them. In your account:
/// everything but the sound (one row a month, plus one row with the words of each lesson).
@MainActor @Observable
final class Tapes {
    private(set) var all: [String: Lesson] = [:]
    /// Lessons whose sound is on this phone.
    private(set) var here: Set<String> = []
    @ObservationIgnored private var words: [String: [Line]] = [:]
    @ObservationIgnored private weak var base: Base?
    @ObservationIgnored private(set) var dir = FileManager.default.temporaryDirectory
    @ObservationIgnored private var unsent: Set<String> = []
    @ObservationIgnored private let disk = DispatchQueue(label: "tape.disk", qos: .utility)

    // MARK: open and close

    func open(_ b: Base) {
        base = b
        guard !b.demo, let uid = b.supa.uid else { return }
        var d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("tapes/\(uid)", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var v = URLResourceValues(); v.isExcludedFromBackup = true // hours of sound would fill iCloud; the text is in your account
        try? d.setResourceValues(v)
        dir = d
        var m: [String: Lesson] = [:]
        let files = (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []
        for f in files where f.pathExtension == "lesson" {
            if let x = try? Data(contentsOf: f), let l = try? JSONDecoder().decode(Lesson.self, from: x) { m[l.id] = l }
        }
        all = m
        here = Set(files.filter { $0.pathExtension == "m4a" && !$0.lastPathComponent.hasPrefix("pressing-") }.map { $0.deletingPathExtension().lastPathComponent })
        unsent = Set(UserDefaults.standard.stringArray(forKey: "tape.unsent") ?? [])
    }
    func close() { all = [:]; here = []; words = [:]; base = nil }

    func sample(_ l: Lesson, _ lines: [Line]) { all[l.id] = l; words[l.id] = lines; here.insert(l.id) }

    // MARK: reading

    /// Newest first.
    var list: [Lesson] { all.values.filter { !$0.gone && $0.state != .recording }.sorted { ($0.dk, $0.start) > ($1.dk, $1.start) } }
    func on(_ dk: String) -> [Lesson] { list.filter { $0.dk == dk }.reversed() }
    func of(_ subject: String) -> [Lesson] { list.filter { $0.subject == subject } }
    /// The last day with lessons on tape.
    var lastDay: String? { list.first?.dk }

    func sound(_ id: String) -> URL { dir.appendingPathComponent(id + ".m4a") }
    func raw(_ id: String) -> URL { dir.appendingPathComponent(id + ".pcm") }
    /// What was heard so far when a second listen was cut short.
    func passes(_ id: String) -> URL { dir.appendingPathComponent(id + ".passes") }
    private func file(_ id: String) -> URL { dir.appendingPathComponent(id + ".lesson") }
    private func text(_ id: String) -> URL { dir.appendingPathComponent(id + ".words") }

    /// The words of a lesson (on this phone, or fetched once from your account).
    func lines(_ id: String) -> [Line] {
        if let w = words[id] { return w }
        guard let d = try? Data(contentsOf: text(id)), let l = try? JSONDecoder().decode([Line].self, from: d) else { return [] }
        words[id] = l
        return l
    }
    func fetchLines(_ id: String) async {
        guard lines(id).isEmpty, let b = base, !b.demo, let row = try? await b.supa.getRow("tape-text-" + id), let a = row["lines"]?.array else { return }
        let l = a.compactMap { x -> Line? in
            guard let v = x.array, v.count >= 3, let t = v[0].double, let e = v[1].double, let s = v[2].string else { return nil }
            return Line(t: t, e: e, s: s)
        }
        guard !l.isEmpty else { return }
        words[id] = l
        write(l, text(id))
        if let x = all[id] { all[id] = x } // screens showing it look again
    }

    // MARK: finding a word

    struct Hit: Identifiable, Hashable { let lesson: String; let line: Line; var id: String { lesson + String(line.t) } }
    /// Every lesson's words, newest first (they're all on this phone, so it's instant).
    func find(_ q: String) async -> [Hit] {
        let ids = list.map(\.id), have = words, d = dir
        return await Task.detached(priority: .userInitiated) {
            var out: [Hit] = []
            for id in ids {
                guard !Task.isCancelled, out.count < 60 else { break }
                let l = have[id] ?? (try? Data(contentsOf: d.appendingPathComponent(id + ".words"))).flatMap { try? JSONDecoder().decode([Line].self, from: $0) } ?? []
                out += l.filter { $0.s.localizedCaseInsensitiveContains(q) }.prefix(6).map { Hit(lesson: id, line: $0) }
            }
            return out
        }.value
    }

    // MARK: writing

    func put(_ lesson: Lesson) {
        var l = lesson
        l.at = Base.ms
        keep(l)
        guard l.state != .recording, let b = base else { return }
        month(l.dk, b).set(l.id, json(l))
    }
    func change(_ id: String, _ f: (inout Lesson) -> Void) {
        guard var l = all[id] else { return }
        f(&l)
        put(l)
    }
    func setLines(_ id: String, _ l: [Line]) {
        words[id] = l
        guard let b = base, !b.demo else { return }
        write(l, text(id))
        unsent.insert(id); saveUnsent()
        Task { await sendWords() }
    }
    /// The sound is pressed and safe.
    func arrived(_ id: String) { here.insert(id) }

    private func keep(_ l: Lesson) {
        all[l.id] = l
        guard let b = base, !b.demo else { return }
        write(l, file(l.id))
    }
    private func write<T: Encodable>(_ v: T, _ to: URL) {
        guard let d = try? JSONEncoder().encode(v) else { return }
        disk.async { try? d.write(to: to, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }
    private func json(_ l: Lesson) -> JSON { (try? JSONEncoder().encode(l)).flatMap(JSON.parse) ?? .null }

    /// How much room the sound takes (bytes).
    func room() async -> Int64 {
        let d = dir
        return await Task.detached {
            ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
                .filter { ["m4a", "pcm"].contains($0.pathExtension) }
                .reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        }.value
    }

    // MARK: your account

    static func area(_ dk: String) -> String { "tape-" + dk.prefix(7) }
    private func month(_ dk: String, _ b: Base) -> CloudRow {
        let r = b.open(Self.area(dk))
        r.mergeEach = { Self.merge($0, $1) }
        return r
    }
    /// The same lesson from two places: the newest wins, but what Claude wrote is never lost.
    private static func merge(_ a: JSON?, _ b: JSON?) -> JSON {
        guard let a, let x = try? JSONDecoder().decode(Lesson.self, from: a.data) else { return b ?? .null }
        guard let b, let y = try? JSONDecoder().decode(Lesson.self, from: b.data) else { return a }
        let l = merge(x, y)
        return l == x ? a : l == y ? b : (try? JSONEncoder().encode(l)).flatMap(JSON.parse) ?? a
    }
    static func merge(_ a: Lesson, _ b: Lesson) -> Lesson {
        var l = a.at >= b.at ? a : b
        let n = (a.notes?.at ?? 0) >= (b.notes?.at ?? 0) ? a : b
        if n.notes != nil { l.notes = n.notes; if !n.cut.isEmpty { l.cut = n.cut } }
        if l.levels.isEmpty { l.levels = a.levels.isEmpty ? b.levels : a.levels }
        return l
    }

    /// Take in what other devices (or your Claude) wrote, send what's still waiting here.
    func sync() async {
        guard let b = base else { return }
        if !b.demo {
            _ = month(IL.today, b); _ = month(IL.add(IL.today, -28), b)
            if all.isEmpty, !UserDefaults.standard.bool(forKey: "tape.months." + (b.supa.uid ?? "")) { await allMonths(b) }
        }
        for (area, row) in b.rows where area.hasPrefix("tape-2") {
            for (k, v) in row.data where k.hasPrefix("2") {
                guard let c = try? JSONDecoder().decode(Lesson.self, from: v.data) else { continue }
                if let mine = all[k] {
                    guard mine.state != .recording else { continue }
                    let m = Self.merge(mine, c)
                    if m != mine { keep(m) }
                } else { keep(c) }
            }
        }
        await sendWords()
    }
    /// A new phone: find every month there is.
    private func allMonths(_ b: Base) async {
        guard let uid = b.supa.uid, let (d, code) = try? await b.supa.rest("app_state", query: [URLQueryItem(name: "key", value: "like.\(uid):tape-2*"), URLQueryItem(name: "select", value: "key")]), code == 200 else { return }
        for r in JSON.parse(d)?.array ?? [] {
            guard let k = r["key"]?.string?.split(separator: ":").last else { continue }
            let row = b.open(String(k)); row.mergeEach = { Self.merge($0, $1) }
            await row.pull(force: true)
        }
        UserDefaults.standard.set(true, forKey: "tape.months." + uid)
    }
    private func sendWords() async {
        guard let b = base, !b.demo, b.supa.uid != nil else { return }
        for id in unsent {
            let l = lines(id)
            guard !l.isEmpty else { unsent.remove(id); continue }
            let a = JSON.arr(l.map { .arr([.num($0.t), .num($0.e), .str($0.s)]) })
            guard (try? await b.supa.patchRow("tape-text-" + id, ["lines": a, "_pushAt": .num(Base.ms)])) != nil else { return }
            unsent.remove(id); saveUnsent()
        }
    }
    private func saveUnsent() { UserDefaults.standard.set(Array(unsent), forKey: "tape.unsent") }

    // MARK: after a crash or an empty battery

    /// Tapes that never got pressed: nothing is lost, finish them now.
    func leftovers() -> [Lesson] {
        guard let b = base, !b.demo else { return [] }
        let raws = Set(((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "pcm" }.map { $0.deletingPathExtension().lastPathComponent })
        return raws.compactMap { all[$0] }
    }
    func drop(_ id: String) {
        all[id] = nil; words[id] = nil; here.remove(id)
        for u in [file(id), text(id), sound(id), raw(id), passes(id)] { try? FileManager.default.removeItem(at: u) }
    }
}
