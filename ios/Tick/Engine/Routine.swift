import Foundation

/// Things that repeat every week (volleyball practice, FRC, the gym), set on the You page
/// and shown in your day like everything else. Synced in uid:settings →
/// tickRoutine = [{id, name, days:[0…6], start:"20:00", end:"21:30", on}]
struct Routine: Identifiable, Hashable {
    static let key = "tickRoutine"
    var id: String
    var name: String
    var days: [Int]
    var start: Int
    var end: Int
    var on: Bool
    var raw: JSON = .obj([:])

    init(id: String = AppModel.newId(), name: String = "", days: [Int] = [], start: Int = 17 * 60, end: Int = 18 * 60, on: Bool = true) {
        self.id = id; self.name = name; self.days = days; self.start = start; self.end = end; self.on = on
    }

    init?(_ j: JSON) {
        guard let id = j["id"]?.string, let name = j["name"]?.string, !name.isEmpty,
              let s = IL.tm(j["start"]?.string), let e = IL.tm(j["end"]?.string) else { return nil }
        self.id = id; self.name = name; start = s; end = max(e, s + 15)
        days = (j["days"]?.array ?? []).compactMap { $0.int }.filter { (0...6).contains($0) }.sorted()
        on = j["on"]?.truthy ?? true
        raw = j
    }

    var json: JSON {
        var o = raw.object ?? [:]
        o["id"] = .str(id); o["name"] = .str(name)
        o["days"] = .arr(days.sorted().map { .num(Double($0)) })
        o["start"] = .str(IL.hhmm(start)); o["end"] = .str(IL.hhmm(end))
        o["on"] = .bool(on)
        return .obj(o)
    }

    /// "Sun and Tue · 20:00–21:30"
    var whenText: String { "\(Routine.daysText(days)) · \(IL.hhmm(start))–\(IL.hhmm(end))" }

    static func daysText(_ d: [Int]) -> String {
        let s = d.sorted()
        if s.count == 7 { return "Every day" }
        if s == [0, 1, 2, 3, 4] { return "Sun to Thu" }
        if s.isEmpty { return "No days picked" }
        let names = s.map { IL.dayShort[$0] }
        if names.count == 1 { return names[0] }
        return names.dropLast().joined(separator: ", ") + " and " + names.last!
    }
}

extension AppModel {
    var routine: [Routine] {
        _ = settingsRow?.rev
        return (settingsRow?.get(Routine.key)?.array ?? []).compactMap(Routine.init)
    }

    private func writeRoutine(_ l: [Routine]) { settingsRow?.set(Routine.key, .arr(l.map(\.json))) }

    func saveRoutine(_ r: Routine) {
        let before = routine
        var l = before
        if let i = l.firstIndex(where: { $0.id == r.id }) { l[i] = r } else { l.append(r) }
        writeRoutine(l)
        offerUndo(before.contains { $0.id == r.id } ? "Saved \(r.name)" : "Added \(r.name)") { [weak self] in self?.writeRoutine(before) }
    }

    func removeRoutine(_ r: Routine) {
        let before = routine
        writeRoutine(before.filter { $0.id != r.id })
        offerUndo("Removed \(r.name)") { [weak self] in self?.writeRoutine(before) }
    }

    func toggleRoutine(_ r: Routine) {
        var n = r; n.on.toggle()
        var l = routine
        if let i = l.firstIndex(where: { $0.id == r.id }) { l[i] = n }
        writeRoutine(l)
    }

    /// What repeats on this day (switched on).
    func routine(on dk: String) -> [Routine] {
        let wd = IL.weekday(dk)
        return routine.filter { $0.on && $0.days.contains(wd) }.sorted { $0.start < $1.start }
    }

    /// Hours of study for each test, split over the three days before it.
    var studyHours: Int { max(1, min(12, settingsRow?.get("tickStudyH")?.int ?? 5)) }
    func setStudyHours(_ h: Int) { settingsRow?.set("tickStudyH", .num(Double(max(1, min(12, h))))) }
    /// Study first, then the hobbies in your routine.
    var studyFirst: Bool { settingsRow?.get("tickStudyFirst")?.bool ?? true }
    func setStudyFirst(_ v: Bool) { settingsRow?.set("tickStudyFirst", .bool(v)) }

    /// Minutes of study `daysBefore` days before a test (1 = the day before).
    func studyMinutes(daysBefore d: Int) -> Int {
        let units = studyHours * 2                    // half hours
        let a1 = Int((Double(units) * 0.4).rounded(.up))
        let rest = units - a1
        let a2 = Int((Double(rest) / 2).rounded(.up))
        let a3 = rest - a2
        return 30 * (d <= 1 ? a1 : d == 2 ? a2 : d == 3 ? a3 : 0)
    }

    /// Something in your routine that starts within half an hour of school ending (FRC
    /// at school, practice next door): the trip home starts after it.
    func afterSchool(_ dk: String, end: Int) -> Routine? {
        routine(on: dk).first { $0.start >= end - 10 && $0.start <= end + 30 }
    }
}
