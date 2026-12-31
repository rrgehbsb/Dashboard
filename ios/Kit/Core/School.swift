import Foundation
import Observation

/// Handasaim timetable for your class, from the website's /api/school (the school's own
/// daily timetable, weekly timetable and class calendar).
/// Settings (synced, uid:school → dashboard:school:v1:timetable):
///   { cls:"10-3", mine:["מתמטיקה", …], trip:true, early:"08:00"|null, hidden:[uid…],
///     lateMin: 15, lateAll: false }   ← lateMin/lateAll are new; `early` is kept for the website
@MainActor @Observable
final class School {
    struct Item: Hashable { let subject: String; let teacher: String }
    struct Period: Identifiable, Hashable {
        var id: Int { n }
        let n: Int
        let start: String?
        let end: String?
        var items: [Item]
        var was: [String]
        var status: String // same | changed | cancelled | added | planned
    }
    struct Test: Identifiable, Hashable {
        var id: String { uid }
        let uid: String
        let date: String
        let title: String
        let subject: String
        let quiz: Bool
    }
    struct Holiday: Hashable { let date: String; let end: String; let title: String }
    struct Settings {
        var cls: String? = nil
        var mine: [String] = []
        var trip = true
        var lateMin = 0
        var lateAll = false
        var hidden: [String] = []
        var raw: JSON = .obj([:])

        static let key = "dashboard:school:v1:timetable"
        init() {}
        init(_ j: JSON?) {
            guard let j, j.object != nil else { return }
            raw = j
            cls = j["cls"]?.string
            mine = j["mine"]?.array?.compactMap { $0.string } ?? []
            trip = j["trip"]?.bool ?? true
            hidden = j["hidden"]?.array?.compactMap { $0.string } ?? []
            if let l = j["lateMin"]?.int { lateMin = l; lateAll = j["lateAll"]?.bool ?? false }
            else if let e = IL.tm(j["early"]?.string) { lateMin = max(0, e - (7 * 60 + 45)); lateAll = false }
        }
        var json: JSON {
            var o = raw.object ?? [:]
            o["cls"] = cls.map { .str($0) } ?? .null
            o["mine"] = .arr(mine.map { .str($0) })
            o["trip"] = .bool(trip)
            o["lateMin"] = .num(Double(lateMin))
            o["lateAll"] = .bool(lateAll)
            // the website only knows "on 07:45 days you may arrive by …"
            o["early"] = lateMin > 0 ? .str(IL.hhmm(7 * 60 + 45 + lateMin)) : .null
            return .obj(o)
        }
    }

    private(set) var cls: String? = nil
    private(set) var week: [Int: [Period]] = [:]
    private(set) var days: [String: (published: Bool, periods: [Period], notes: [(n: Int?, text: String, full: Bool)])] = [:]
    private(set) var tests: [Test] = []
    /// Subjects that share split lessons (cyber with electronics, math with fast-track math…).
    private(set) var neighbours: [String: Set<String>] = [:]
    private(set) var holidays: [Holiday] = []
    private(set) var fetchedAt: Date? = nil
    private(set) var failed = false
    private(set) var classes: [(id: String, name: String)] = []
    private var loading = false

    // MARK: loading

    /// The timetable saved on the phone, before any internet.
    func warm(cls: String?) {
        guard let cls, !cls.isEmpty else { return }
        if self.cls != cls {
            self.cls = cls
            week = [:]; days = [:]; tests = []; holidays = []; neighbours = [:]; fetchedAt = nil
            if let d = try? Data(contentsOf: Self.cacheURL(cls)) { apply(d, at: (try? FileManager.default.attributesOfItem(atPath: Self.cacheURL(cls).path)[.modificationDate] as? Date) ?? nil) }
        }
    }

    func load(cls: String?, force: Bool = false) async {
        guard let cls, !cls.isEmpty else { return }
        warm(cls: cls)
        // evenings (when the school posts tomorrow) check more often
        let m = IL.nowMin, fresh: Double = (m >= 18 * 60 && m <= 23 * 60 + 30) ? 120 : 300
        if !force, let f = fetchedAt, Date().timeIntervalSince(f) < fresh { return }
        guard !loading else { return }
        loading = true
        defer { loading = false }
        var c = URLComponents(url: Supa.site.appendingPathComponent("api/school"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "cls", value: cls)]
        var r = URLRequest(url: c.url!)
        r.timeoutInterval = 25
        do {
            let (d, resp) = try await URLSession.shared.data(for: r)
            guard (resp as? HTTPURLResponse)?.statusCode == 200, JSON.parse(d)?["ok"]?.bool == true else { failed = true; return }
            try? d.write(to: Self.cacheURL(cls), options: .atomic)
            apply(d, at: Date())
            failed = false
        } catch { failed = true }
    }

    func loadClasses() async {
        guard classes.isEmpty else { return }
        var c = URLComponents(url: Supa.site.appendingPathComponent("api/school"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "classes", value: "1")]
        guard let (d, _) = try? await URLSession.shared.data(from: c.url!), let j = JSON.parse(d) else { return }
        classes = (j["classes"]?.array ?? []).compactMap { x in
            guard let id = x["id"]?.string else { return nil }
            return (id, x["name"]?.string ?? id)
        }
    }

    private static func cacheURL(_ cls: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("school-\(cls).json")
    }

    private func apply(_ d: Data, at: Date?) {
        guard let j = JSON.parse(d) else { return }
        fetchedAt = at
        var w: [Int: [Period]] = [:]
        for (k, list) in j["week"]?.object ?? [:] {
            w[Int(k) ?? 0] = (list.array ?? []).compactMap { p in
                guard let n = p["n"]?.int else { return nil }
                return Period(n: n, start: p["start"]?.string, end: p["end"]?.string,
                              items: (p["items"]?.array ?? []).compactMap { $0.string.map { Item(subject: $0, teacher: "") } }, was: [], status: "planned")
            }.sorted { $0.n < $1.n }
        }
        week = w
        var ds: [String: (published: Bool, periods: [Period], notes: [(n: Int?, text: String, full: Bool)])] = [:]
        for (dk, v) in j["days"]?.object ?? [:] {
            let pub = v["published"]?.bool ?? false
            let periods: [Period] = (v["periods"]?.array ?? []).compactMap { p in
                guard let n = p["n"]?.int else { return nil }
                let items: [Item] = (p["items"]?.array ?? []).compactMap { e in
                    if let s = e.string { return Item(subject: s, teacher: "") }
                    return Item(subject: e["subject"]?.string ?? "", teacher: e["teacher"]?.string ?? "")
                }
                return Period(n: n, start: p["start"]?.string, end: p["end"]?.string, items: items,
                              was: (p["was"]?.array ?? []).compactMap { $0.string ?? $0["subject"]?.string }, status: p["status"]?.string ?? "same")
            }.sorted { $0.n < $1.n }
            let notes = (v["notes"]?.array ?? []).map { (n: $0["n"]?.int, text: $0["text"]?.string ?? "", full: $0["full"]?.bool ?? false) }
            ds[dk] = (pub, periods, notes)
        }
        days = ds
        var nb: [String: Set<String>] = [:]
        func add(_ subjects: [String]) {
            let l = Array(Set(subjects.map(Self.norm).filter { !$0.isEmpty }))
            guard l.count > 1 else { return }
            for a in l { nb[a, default: []].formUnion(l.filter { $0 != a }) }
        }
        for d in w.values { for p in d { add(p.items.map(\.subject)) } }
        for d in ds.values { for p in d.periods { add(p.items.map(\.subject)); add(p.was) } }
        neighbours = nb
        let cal = j["calendar"]
        tests = (cal?["tests"]?.array ?? []).compactMap { t in
            guard let uid = t["uid"]?.string, let date = t["date"]?.string else { return nil }
            return Test(uid: uid, date: date, title: t["title"]?.string ?? "", subject: t["subject"]?.string ?? "", quiz: t["quiz"]?.bool ?? false)
        }
        holidays = (cal?["holidays"]?.array ?? []).compactMap { h in
            guard let d = h["date"]?.string else { return nil }
            return Holiday(date: d, end: h["end"]?.string ?? d, title: h["title"]?.string ?? "Holiday")
        }
    }

    // MARK: your lessons

    nonisolated static let alias = ["מעבדת פיזיקה": "פיזיקה", "מעבדת פיסיקה": "פיזיקה", "פיסיקה": "פיזיקה", "שעת מחנך": "חינוך", "מתמטיקה טכניונית": "מתמטיקה מואץ"]
    nonisolated static func norm(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "[\"״׳']", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "(^|\\s)תלן(?=\\s|$)", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        t = t.replacingOccurrences(of: "\\s+\\d+$", with: "", options: .regularExpression)
        return alias[t] ?? t
    }

    nonisolated static func picks(_ mine: [String]) -> [(s: String, t: String?)] {
        mine.map { m -> (s: String, t: String?) in
            if let i = m.firstIndex(of: "|") { return (norm(String(m[..<i])), String(m[m.index(after: i)...])) }
            return (norm(m), nil)
        }
    }
    /// You picked a different group for the lessons this subject shares a slot with.
    nonisolated static func otherGroup(_ subject: String, _ picks: [(s: String, t: String?)], _ nb: [String: Set<String>]) -> Bool {
        guard let n = nb[subject] else { return false }
        return !picks.contains { $0.s == subject } && picks.contains { n.contains($0.s) }
    }

    /// Where a lesson splits into groups, only yours. One lesson on its own is the whole
    /// class's, unless it's a group subject and you're in another group (e.g. only
    /// electronics is listed and you're in cyber).
    nonisolated static func myItems(_ items: [Item], mine: [String], nb: [String: Set<String>] = [:]) -> [Item] {
        guard !mine.isEmpty else { return items }
        let picks = Self.picks(mine)
        if items.count <= 1 { return items.filter { !otherGroup(norm($0.subject), picks, nb) } }
        return items.filter { e in
            let P = picks.filter { $0.s == norm(e.subject) }
            guard !P.isEmpty else { return false }
            let T = P.compactMap { $0.t }
            return T.isEmpty || e.teacher.isEmpty || T.contains(e.teacher)
        }
    }

    func holiday(_ dk: String) -> Holiday? { holidays.first { dk >= $0.date && dk <= $0.end } }

    /// Your lessons on a day: the school's update if it's posted, else the weekly plan.
    func lessons(_ dk: String, _ s: Settings) -> (published: Bool, periods: [Period], notes: [String], holiday: Holiday?) {
        let hol = holiday(dk)
        if let d = days[dk], d.published {
            let ps = d.periods.map { p -> Period in
                var q = p
                q.items = Self.myItems(p.items, mine: s.mine, nb: neighbours)
                if !s.mine.isEmpty, ["changed", "added", "cancelled"].contains(p.status) {
                    let was = Self.myItems(p.was.map { Item(subject: $0, teacher: "") }, mine: s.mine, nb: neighbours).map(\.subject)
                    if q.items.isEmpty { q.status = was.isEmpty ? "same" : "cancelled" }
                    else if was.isEmpty { q.status = "added" }
                    else { q.status = Set(q.items.map { Self.norm($0.subject) }) == Set(was.map { Self.norm($0) }) ? "same" : "changed" }
                    q.was = was
                }
                return q
            }
            return (true, ps, d.notes.map(\.text), hol)
        }
        let wd = IL.weekday(dk)
        let base = wd <= 4 ? week[wd] ?? [] : []
        return (false, base.map { p in var q = p; q.items = Self.myItems(p.items, mine: s.mine, nb: neighbours); return q }, [], hol)
    }

    // MARK: tests for your groups

    /// Which group subjects a calendar test is about: "מבחן סייבר" → סייבר, "מבחן באפליקציה" →
    /// פיתוח אפליקציות. Words match by stem (Hebrew adds ב/ה/ו in front and ות/ים/ה at the end).
    nonisolated private static let testStop: Set<String> = ["מבחן", "בחינה", "בגרות", "מתכונת", "בוחן", "מועד", "מסכם", "חורף", "קיץ", "שיפור", "שיפורים", "כיתה", "ארצית", "מיני"]
    nonisolated static func stems(_ name: String) -> [String] {
        let clean = name.replacingOccurrences(of: "[\"״׳'()–\\-/,.:]", with: " ", options: .regularExpression)
        return clean.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init).filter { !testStop.contains($0) }.map { w -> String in
            var x = w
            if x.hasPrefix("ו"), x.count >= 4, !x.dropFirst().hasPrefix("ו") { x.removeFirst() }
            if x.hasSuffix("ות") || x.hasSuffix("ים") { x.removeLast(2) } else if x.hasSuffix("ה") || x.hasSuffix("ת") { x.removeLast() }
            return x
        }.filter { $0.count >= 3 }
    }
    /// g is a narrower name inside h ("ביוטכנולוגיה" inside "יישומים בביוטכנולוגיה").
    nonisolated static func within(_ g: String, _ h: String) -> Bool {
        let a = stems(g), b = stems(h)
        return !a.isEmpty && a.allSatisfy { w in b.contains { $0.contains(w) } }
    }
    func groupsIn(_ text: String) -> [String] {
        let t = text.replacingOccurrences(of: "[\"״׳']", with: "", options: .regularExpression)
        let all = Array(neighbours.keys)
        let full = all.filter { g in let st = Self.stems(g); return !st.isEmpty && st.allSatisfy { t.contains($0) } }
        let used = Set(full.flatMap { Self.stems($0) })
        let part = all.filter { g in !full.contains(g) && Self.stems(g).contains { $0.count >= 4 && !used.contains($0) && t.contains($0) } }
        let exact = full.filter { g in !full.contains { h in h != g && Self.within(g, h) && !Self.within(h, g) } }
        return exact + part
    }
    func testGroups(_ t: Test) -> [String] { let a = groupsIn(t.title); return a.isEmpty ? groupsIn(t.subject) : a }
    /// A test is yours unless it's only for groups you're not in.
    func isMine(_ t: Test, _ s: Settings) -> Bool {
        if t.title.contains("יום חופש") { return false }
        let picks = Self.picks(s.mine)
        guard !picks.isEmpty else { return true }
        let m = testGroups(t)
        guard !m.isEmpty else { return true }
        if m.contains(where: { g in picks.contains { $0.s == g || Self.within(g, $0.s) } }) { return true }
        return !m.allSatisfy { Self.otherGroup($0, picks, neighbours) }
    }
    /// The best Hebrew name for a test's subject: the one group it's about, else the calendar's subject.
    func testSubject(_ t: Test) -> String { let a = groupsIn(t.title); return a.count == 1 ? a[0] : t.subject }

    /// When your school day starts and ends (nil = no school for you that day).
    func dayTimes(_ dk: String, _ s: Settings) -> DayTimes? {
        guard cls != nil, !week.isEmpty || !days.isEmpty else { return nil }
        if holiday(dk) != nil { return nil }
        let v = lessons(dk, s)
        let real = v.periods.filter { $0.status != "cancelled" && !$0.items.isEmpty && $0.start != nil }
        guard let first = real.first, let last = real.last, let start = IL.tm(first.start) else { return nil }
        let end = IL.tm(last.end) ?? IL.tm(last.start) ?? start + 45
        let late = (s.lateAll || first.start == "07:45") ? s.lateMin : 0
        return DayTimes(start: start, end: end, by: start + late, lateOK: late, published: v.published,
                        firstLesson: first.items.first.map { Self.norm($0.subject) })
    }

    /// Subjects that split into groups (for "your groups" in settings).
    var groupSubjects: [String] {
        var out = Set<String>()
        for d in week.values { for p in d where p.items.count > 1 { p.items.forEach { out.insert(Self.norm($0.subject)) } } }
        for d in days.values { for p in d.periods where p.items.count > 1 { p.items.forEach { out.insert(Self.norm($0.subject)) } } }
        return out.sorted()
    }

    /// How many of your lessons changed on a posted day.
    func changes(_ dk: String, _ s: Settings) -> Int? {
        let v = lessons(dk, s)
        guard v.published else { return nil }
        return v.periods.filter { ["changed", "cancelled", "added"].contains($0.status) }.count
    }
}

/// When a school day starts and ends for you.
struct DayTimes {
    var start: Int
    var end: Int
    var by: Int          // when you need to be there (start, or later if you may arrive late)
    var lateOK: Int      // how late you're allowed to be, in minutes
    var published: Bool  // the school posted this day (else it's the weekly plan)
    var firstLesson: String? = nil
}

/// English names for the common subjects (the school writes them in Hebrew).
enum Subjects {
    static let en: [String: String] = [
        "מתמטיקה": "Math", "מתמטיקה מואץ": "Math (fast track)", "אנגלית": "English", "היסטוריה": "History", "ספרות": "Literature",
        "לשון": "Hebrew", "תנך": "Bible", "תנ\"ך": "Bible", "אזרחות": "Civics", "פיזיקה": "Physics", "כימיה": "Chemistry", "כימיה ומדעים": "Chemistry",
        "ביולוגיה": "Biology", "ביוטכנולוגיה": "Biotech", "מדעי המחשב": "Computer science", "חינוך גופני": "PE", "חינוך": "Homeroom",
        "חשמל": "Electricity", "מערכות ספרתיות": "Digital systems", "סייבר": "Cyber", "אלגוריתמיקה": "Algorithms", "תבא": "Project",
        "תב\"א": "Project", "ערבית": "Arabic", "צרפתית": "French", "מדעים": "Science", "גיאוגרפיה": "Geography", "אמנות": "Art", "מוזיקה": "Music",
        "מעבדת ביו": "Bio lab", "חשמל ואלקטרוניקה": "Electronics", "פיתוח אפליקציות": "App development", "יישומים בביוטכנולוגיה": "Biotech applications",
        "מעבדת כימיה": "Chemistry lab", "אזרחות ומורשת": "Civics", "לשון עברית": "Hebrew", "מדעי המחשב וסייבר": "Computer science and cyber",
        "מדעי ההנדסה וטכנולוגיה": "Engineering", "טכנולוגיה מוכללת": "Technology", "חינוך תעבורתי": "Road safety", "פסיכולוגיה": "Psychology"
    ]
    static func name(_ he: String) -> String {
        let n = School.norm(he)
        return en[n] ?? en[he] ?? he
    }
    /// The round picture of a subject.
    static func icon(_ he: String) -> String {
        let n = name(he).lowercased()
        let all: [(String, String)] = [
            ("cyber", "lock.fill"), ("math", "function"), ("physics", "atom"), ("history", "building.columns.fill"), ("english", "textformat.abc"),
            ("literature", "books.vertical.fill"), ("hebrew", "text.book.closed.fill"), ("bible", "scroll.fill"), ("civics", "person.2.fill"),
            ("chemistry", "flask.fill"), ("bio", "leaf.fill"), ("computer", "chevron.left.forwardslash.chevron.right"), ("algorithms", "point.3.connected.trianglepath.dotted"),
            ("app development", "iphone"), ("pe", "figure.run"), ("electr", "bolt.fill"), ("digital", "cpu.fill"), ("science", "atom"), ("engineering", "gearshape.fill"),
            ("technology", "gearshape.fill"), ("arabic", "character.bubble.fill"), ("french", "character.bubble.fill"), ("geography", "globe.europe.africa.fill"),
            ("art", "paintpalette.fill"), ("music", "music.note"), ("road", "car.fill"), ("psychology", "brain.fill"), ("homeroom", "house.fill"), ("project", "lightbulb.fill")
        ]
        return all.first { $0.0.count < 4 ? n == $0.0 : n.contains($0.0) }?.1 ?? "book.fill"
    }
    /// "מבחן במתמטיקה" → "Math test"
    static func testTitle(_ t: School.Test, subject: String? = nil) -> String {
        let su = subject ?? t.subject
        if !su.isEmpty { return "\(name(su)) \(t.quiz ? "quiz" : "test")" }
        return t.title
    }
}
