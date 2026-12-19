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
    private(set) var holidays: [Holiday] = []
    private(set) var fetchedAt: Date? = nil
    private(set) var failed = false
    private(set) var classes: [(id: String, name: String)] = []
    private var loading = false

    // MARK: loading

    func load(cls: String?, force: Bool = false) async {
        guard let cls, !cls.isEmpty else { return }
        if self.cls != cls {
            self.cls = cls
            week = [:]; days = [:]; tests = []; holidays = []; fetchedAt = nil
            if let d = try? Data(contentsOf: Self.cacheURL(cls)) { apply(d, at: (try? FileManager.default.attributesOfItem(atPath: Self.cacheURL(cls).path)[.modificationDate] as? Date) ?? nil) }
        }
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

    /// Where a lesson splits into groups, only yours (a whole-class lesson is always yours).
    nonisolated static func myItems(_ items: [Item], mine: [String]) -> [Item] {
        guard !mine.isEmpty, items.count > 1 else { return items }
        let picks = mine.map { m -> (s: String, t: String?) in
            if let i = m.firstIndex(of: "|") { return (norm(String(m[..<i])), String(m[m.index(after: i)...])) }
            return (norm(m), nil)
        }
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
                q.items = Self.myItems(p.items, mine: s.mine)
                if !s.mine.isEmpty, ["changed", "added", "cancelled"].contains(p.status) {
                    let was = Self.myItems(p.was.map { Item(subject: $0, teacher: "") }, mine: s.mine).map(\.subject)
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
        return (false, base.map { p in var q = p; q.items = Self.myItems(p.items, mine: s.mine); return q }, [], hol)
    }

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

/// English names for the common subjects (the school writes them in Hebrew).
enum Subjects {
    static let en: [String: String] = [
        "מתמטיקה": "Math", "מתמטיקה מואץ": "Math (fast track)", "אנגלית": "English", "היסטוריה": "History", "ספרות": "Literature",
        "לשון": "Hebrew", "תנך": "Bible", "תנ\"ך": "Bible", "אזרחות": "Civics", "פיזיקה": "Physics", "כימיה": "Chemistry", "כימיה ומדעים": "Chemistry",
        "ביולוגיה": "Biology", "ביוטכנולוגיה": "Biotech", "מדעי המחשב": "Computer science", "חינוך גופני": "PE", "חינוך": "Homeroom",
        "חשמל": "Electricity", "מערכות ספרתיות": "Digital systems", "סייבר": "Cyber", "אלגוריתמיקה": "Algorithms", "תבא": "Project",
        "תב\"א": "Project", "ערבית": "Arabic", "צרפתית": "French", "מדעים": "Science", "גיאוגרפיה": "Geography", "אמנות": "Art", "מוזיקה": "Music"
    ]
    static func name(_ he: String) -> String {
        let n = School.norm(he)
        return en[n] ?? en[he] ?? he
    }
    /// "מבחן במתמטיקה" → "Math test"
    static func testTitle(_ t: School.Test) -> String {
        if !t.subject.isEmpty { return "\(name(t.subject)) \(t.quiz ? "quiz" : "test")" }
        return t.title
    }
}
