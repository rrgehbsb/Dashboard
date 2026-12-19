import Foundation
import UIKit

/// Gym and food, on the same rows and keys as the website:
///  uid:po-coach  dashboard:gym:v1:template = [{id, name, exercises:[{id, name, sets, repMin, repMax, target:"80kg", bw?, unilateral?}]}]
///                dashboard:gym:v1:logs     = {"YYYY-MM-DD": {exId: {set0:"80kg x 8", set0R…, nm, dn}}}
///  uid:food      days = {"YYYY-MM-DD": {entries:[{id, group, foodId, name, qty, unit, n:{kcal, protein_g…}, src, at, updatedAt, deleted?}]}}
///                custom = {kcal?, protein_g?, _at}
enum BodyKit {
    static let tplKey = "dashboard:gym:v1:template", logKey = "dashboard:gym:v1:logs", actKey = "dashboard:gym:v1:activeDay"

    /// Same day, same exercise: the second side wins (as the website does).
    static func mergeLogs(_ a: JSON?, _ b: JSON?) -> JSON {
        guard let ao = a?.object else { return b ?? .obj([:]) }
        guard let bo = b?.object else { return a ?? .obj([:]) }
        var out: [String: JSON] = [:]
        for dk in Set(ao.keys).union(bo.keys) {
            let da = ao[dk]?.object ?? [:], db = bo[dk]?.object ?? [:]
            var day: [String: JSON] = [:]
            for id in Set(da.keys).union(db.keys) { day[id] = db[id] ?? da[id] }
            out[dk] = .obj(day)
        }
        return .obj(out)
    }

    /// Food days merge entry by entry (by id, the newer edit wins).
    static func mergeDays(_ a: JSON?, _ b: JSON?) -> JSON {
        let ao = a?.object ?? [:], bo = b?.object ?? [:]
        var out: [String: JSON] = [:]
        for dk in Set(ao.keys).union(bo.keys) {
            let da = ao[dk] ?? .obj([:]), db = bo[dk] ?? .obj([:])
            var byId: [String: JSON] = [:], order: [String] = []
            for e in (da["entries"]?.array ?? []) + (db["entries"]?.array ?? []) {
                guard let id = e["id"]?.string else { continue }
                if let cur = byId[id] {
                    let t = { (x: JSON) in x["updatedAt"]?.double ?? x["at"]?.double ?? 0 }
                    if t(e) >= t(cur) { byId[id] = e }
                } else { byId[id] = e; order.append(id) }
            }
            var day = db.object ?? da.object ?? [:]
            day["entries"] = .arr(order.compactMap { byId[$0] })
            if day["note"] == nil, let n = da["note"] { day["note"] = n }
            out[dk] = .obj(day)
        }
        return .obj(out)
    }

    // MARK: gym model

    struct Exercise: Identifiable, Hashable {
        let id: String
        let name: String
        let sets: Int
        let repMin: Int
        let repMax: Int
        let target: Double?
        let unit: String
        let bw: Bool
        let unilateral: Bool
        var step: Double { if let t = target, t <= 12 { return 1.25 }; return 2.5 }

        init?(_ j: JSON) {
            guard let id = j["id"]?.string, let name = j["name"]?.string else { return nil }
            self.id = id; self.name = name
            sets = max(1, j["sets"]?.int ?? 3)
            repMin = j["repMin"]?.int ?? 8
            repMax = max(repMin, j["repMax"]?.int ?? 12)
            let t = j["target"]?.string ?? ""
            target = Double(t.replacingOccurrences(of: ",", with: ".").filter { "0123456789.".contains($0) })
            unit = t.lowercased().contains("lb") ? "lb" : "kg"
            bw = j["bw"]?.truthy ?? false
            unilateral = j["unilateral"]?.truthy ?? false
        }
    }
    struct Workout: Identifiable, Hashable {
        let id: String
        let name: String
        let exercises: [Exercise]
    }
    struct SetVal: Hashable { var w: Double?; var r: Double }
    struct Plan { var w: Double?; var r: Int; var tip: String }

    static func parseSet(_ s: String?) -> SetVal? {
        let raw = (s ?? "").trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty else { return nil }
        if let m = raw.firstMatch(of: /(\d+(?:[.,]\d+)?)\s*(?:kg|lb)?\s*[x×*]\s*(\d+(?:[.,]\d+)?)/.ignoresCase()) {
            return SetVal(w: Double(m.1.replacingOccurrences(of: ",", with: ".")), r: Double(m.2.replacingOccurrences(of: ",", with: ".")) ?? 0)
        }
        let nums = raw.matches(of: /\d+(?:\.\d+)?/).map { Double(raw[$0.range]) ?? 0 }
        if nums.count == 1 { return SetVal(w: nil, r: nums[0]) }
        return nil
    }

    static func num(_ d: Double) -> String {
        d == d.rounded() ? String(Int(d)) : String(format: "%g", (d * 100).rounded() / 100)
    }

    /// What the website writes: "80kg x 8", or just "9" for body weight.
    static func text(_ ex: Exercise, _ v: SetVal) -> String {
        (ex.bw || v.w == nil) ? num(v.r) : "\(num(v.w!))\(ex.unit) x \(num(v.r))"
    }
    /// What the button shows: "80×8", or "9".
    static func label(_ ex: Exercise, _ v: SetVal) -> String {
        (ex.bw || v.w == nil) ? num(v.r) : "\(num(v.w!))×\(num(v.r))"
    }

    // MARK: food guesses (only when the AI can't be used)

    static let rough: [(String, Double, Double)] = [
        ("egg", 78, 6), ("toast", 80, 3), ("bread", 80, 3), ("rice", 200, 4), ("chicken", 250, 35), ("pasta", 350, 12),
        ("banana", 105, 1), ("apple", 95, 0), ("yogurt", 150, 12), ("milk", 120, 8), ("oat", 300, 10), ("pita", 165, 5),
        ("hummus", 180, 6), ("schnitzel", 400, 30), ("salad", 100, 2), ("pizza", 285, 12), ("burger", 500, 25),
        ("shake", 160, 30), ("coffee", 60, 3), ("cheese", 110, 7), ("tuna", 120, 26), ("falafel", 330, 13),
        ("shawarma", 600, 40), ("cereal", 200, 5), ("sandwich", 350, 15), ("steak", 450, 45), ("fish", 250, 30)
    ]

    static func guess(_ text: String) -> (kcal: Double, protein: Double)? {
        let t = text.lowercased()
        var k = 0.0, p = 0.0
        for (w, kc, pr) in rough where t.contains(w) {
            var n = 1.0
            if let m = t.firstMatch(of: try! Regex("(\\d+)\\s*\(w)")), let v = Double(m.output[1].substring ?? "") { n = v }
            k += kc * n; p += pr * n
        }
        return k > 0 ? (k, p) : nil
    }

    // MARK: demo

    static func demoGym() -> [String: JSON] {
        let ex = { (id: String, name: String, sets: Int, lo: Int, hi: Int, t: String, bw: Bool) -> JSON in
            .obj(["id": .str(id), "name": .str(name), "sets": .num(Double(sets)), "repMin": .num(Double(lo)), "repMax": .num(Double(hi)), "target": .str(t), "bw": .bool(bw)])
        }
        let ago = { (n: Int) in IL.add(IL.today, -n) }
        return [
            tplKey: .arr([
                .obj(["id": "d1", "name": "Upper body A", "exercises": .arr([ex("bench", "Bench press", 3, 6, 8, "80kg", false), ex("row", "Barbell row", 3, 8, 10, "60kg", false), ex("pull", "Pull-ups", 3, 6, 10, "", true)])]),
                .obj(["id": "d2", "name": "Legs", "exercises": .arr([ex("squat", "Back squat", 3, 5, 6, "97.5kg", false)])])
            ]),
            logKey: .obj([
                ago(60): .obj(["bench": .obj(["set0": "72.5kg x 8", "set1": "72.5kg x 7", "set2": "72.5kg x 6"]), "pull": .obj(["set0": "5", "set1": "5", "set2": "4"])]),
                ago(6): .obj(["squat": .obj(["set0": "95kg x 6", "set1": "95kg x 6", "set2": "95kg x 5"])]),
                ago(4): .obj(["bench": .obj(["set0": "80kg x 8", "set1": "80kg x 8", "set2": "80kg x 7"]), "row": .obj(["set0": "60kg x 10", "set1": "60kg x 10", "set2": "60kg x 9"]),
                              "pull": .obj(["set0": "9", "set1": "8", "set2": "7"])])
            ])
        ]
    }

    static func demoFood() -> [String: JSON] {
        let t = IL.today
        let at = { (m: Int) in JSON.num((IL.date(t, m).timeIntervalSince1970 * 1000).rounded()) }
        let e = { (id: String, g: String, name: String, k: Double, p: Double, m: Int) -> JSON in
            .obj(["id": .str(id), "group": .str(g), "name": .str(name), "qty": 1, "unit": "serving", "n": .obj(["kcal": .num(k), "protein_g": .num(p)]), "src": "ai", "at": at(m), "updatedAt": at(m)])
        }
        return [
            "days": .obj([t: .obj(["entries": .arr([e("e1", "breakfast", "Oatmeal with banana", 380, 12, 7 * 60), e("e2", "lunch", "Chicken pita at school", 620, 42, 12 * 60 + 10), e("e3", "snacks", "Protein shake", 160, 30, 16 * 60 + 30)])]),
                          IL.add(t, -1): .obj(["entries": .arr([e("e4", "snacks", "Protein shake", 160, 30, 17 * 60), e("e5", "breakfast", "Oatmeal", 380, 12, 7 * 60)])])]),
            "custom": .obj(["kcal": 2600, "protein_g": 130, "_at": 1])
        ]
    }
}

// MARK: gym

extension AppModel {
    var workouts: [BodyKit.Workout] {
        _ = gymRow?.rev
        return (gymRow?.get(BodyKit.tplKey)?.array ?? []).compactMap { d in
            guard let id = d["id"]?.string else { return nil }
            return BodyKit.Workout(id: id, name: d["name"]?.string ?? "Workout", exercises: (d["exercises"]?.array ?? []).compactMap(BodyKit.Exercise.init))
        }
    }
    var gymLogs: [String: JSON] { _ = gymRow?.rev; return gymRow?.get(BodyKit.logKey)?.object ?? [:] }

    private func hasLog(_ day: JSON?, _ w: BodyKit.Workout) -> Bool {
        guard let day else { return false }
        return w.exercises.contains { ex in
            (day[ex.id]?.object ?? [:]).contains { k, v in k.hasPrefix("set") && !(v.string ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        }
    }

    /// Today's workout: the one you trained today, else the one after your last, else your first.
    func currentWorkout(picked: String?) -> BodyKit.Workout? {
        let all = workouts
        guard !all.isEmpty else { return nil }
        if let picked, let w = all.first(where: { $0.id == picked }) { return w }
        let L = gymLogs
        if let w = all.first(where: { hasLog(L[IL.today], $0) || (L[IL.today]?["__new"]?[$0.id]?.truthy ?? false) }) { return w }
        for dk in L.keys.filter({ $0.count == 10 && $0 < IL.today }).sorted().reversed() {
            if let i = all.firstIndex(where: { hasLog(L[dk], $0) }) { return all[(i + 1) % all.count] }
        }
        let act = gymRow?.get(BodyKit.actKey)?.string
        return all.first { $0.id == act } ?? all[0]
    }

    /// The day this session is written to: today, or earlier this week if you trained it then
    /// and haven't started it again today.
    func sessionKey(_ w: BodyKit.Workout) -> String {
        let L = gymLogs, t = IL.today
        if hasLog(L[t], w) || (L[t]?["__new"]?[w.id]?.truthy ?? false) { return t }
        let ws = IL.add(t, -IL.weekday(t))
        return L.keys.filter { $0.count == 10 && $0 >= ws && $0 < t && hasLog(L[$0], w) }.sorted().last ?? t
    }

    func setCell(_ ex: BodyKit.Exercise, _ i: Int, in sk: String) -> String? {
        let v = gymLogs[sk]?[ex.id]?["set\(i)"]?.string ?? ""
        return v.trimmingCharacters(in: .whitespaces).isEmpty ? nil : v
    }

    func lastSession(_ ex: BodyKit.Exercise, before dk: String) -> (dk: String, sets: [BodyKit.SetVal])? {
        let L = gymLogs
        for d in L.keys.filter({ $0.count == 10 && $0 < dk }).sorted().reversed() {
            guard let log = L[d]?[ex.id]?.object else { continue }
            let sets = log.keys.filter { $0.range(of: #"^set\d+$"#, options: .regularExpression) != nil }.sorted { (Int($0.dropFirst(3)) ?? 0) < (Int($1.dropFirst(3)) ?? 0) }
                .compactMap { BodyKit.parseSet(log[$0]?.string) }
            if !sets.isEmpty { return (d, sets) }
        }
        return nil
    }

    /// This session's plan from the last one (the website's progression rules).
    func plan(_ ex: BodyKit.Exercise, sk: String) -> BodyKit.Plan {
        guard let prev = lastSession(ex, before: sk) else {
            return BodyKit.Plan(w: ex.bw ? nil : ex.target, r: ex.repMin, tip: ex.target == nil || ex.bw ? "First time · aim for \(ex.repMin) reps" : "First time · \(BodyKit.num(ex.target!)) \(ex.unit) for \(ex.repMin)")
        }
        let gap = IL.daysFrom(sk, to: prev.dk)
        let reps = prev.sets.map(\.r)
        let avg = reps.reduce(0, +) / Double(reps.count)
        let weights = prev.sets.compactMap(\.w)
        if ex.bw || weights.isEmpty {
            if gap > 21 { return BodyKit.Plan(w: nil, r: max(ex.repMin, Int(avg.rounded())), tip: "Back after a break · same as last time") }
            let t = avg >= Double(ex.repMin) ? Int(avg.rounded(.up)) + 1 : ex.repMin
            return BodyKit.Plan(w: nil, r: t, tip: "Body weight · aim for \(t) on each set")
        }
        let w = weights.max()!
        if gap > 21 { return BodyKit.Plan(w: w, r: ex.repMin, tip: "Back after a break · same weight as last time") }
        if avg >= Double(ex.repMax) {
            let nw = ((w + ex.step) / ex.step).rounded() * ex.step
            return BodyKit.Plan(w: nw, r: ex.repMin, tip: "Up to \(BodyKit.num(nw)) \(ex.unit) today, \(ex.repMin) reps is enough")
        }
        if avg >= Double(ex.repMin) {
            let t = min(ex.repMax, Int(avg.rounded(.up)) + 1)
            return BodyKit.Plan(w: w, r: t, tip: "Get \(ex.repMax) on all \(ex.sets) and next time it goes up to \(BodyKit.num(((w + ex.step) / ex.step).rounded() * ex.step))")
        }
        return BodyKit.Plan(w: w, r: ex.repMin, tip: "Same as last time · aim for \(ex.repMin)")
    }

    /// "Last: 80 × 8, 8, 7"
    func lastText(_ ex: BodyKit.Exercise, sk: String) -> String {
        guard let prev = lastSession(ex, before: sk) else { return "New" }
        let ws = Set(prev.sets.compactMap(\.w))
        let reps = prev.sets.map { BodyKit.num($0.r) }.joined(separator: ", ")
        if ws.isEmpty || ex.bw { return "Last: \(reps)" }
        if ws.count == 1 { return "Last: \(BodyKit.num(ws.first!)) × \(reps)" }
        return "Last: " + prev.sets.map { BodyKit.label(ex, $0) }.joined(separator: ", ")
    }

    /// Log (or clear, with nil) one set. Undo puts it back.
    func logSet(_ ex: BodyKit.Exercise, _ i: Int, in w: BodyKit.Workout, text: String?) {
        let sk = sessionKey(w)
        let before = gymRow?.get(BodyKit.logKey) ?? .obj([:])
        var all = before.object ?? [:]
        var day = all[sk]?.object ?? [:]
        var e = day[ex.id]?.object ?? [:]
        for key in ["set\(i)"] + (ex.unilateral ? ["set\(i)R"] : []) { e[key] = text.map { .str($0) } }
        e["nm"] = .str(ex.name); e["dn"] = .str(w.name)
        day[ex.id] = .obj(e)
        all[sk] = .obj(day)
        gymRow?.set(BodyKit.logKey, .obj(all))
        gymRow?.set(BodyKit.actKey, .str(w.id))
        if text == nil { offerUndo("Set cleared") { [weak self] in self?.gymRow?.set(BodyKit.logKey, before) } }
    }

    /// Your best sets, and how far they've come.
    func records() -> [(name: String, best: String, from: String)] {
        var out: [(String, String, String, Double)] = []
        let L = gymLogs
        let days = L.keys.filter { $0.count == 10 }.sorted()
        var seen = Set<String>()
        for w in workouts {
            for ex in w.exercises where !seen.contains(ex.id) {
                seen.insert(ex.id)
                var best: (BodyKit.SetVal, Double)? = nil
                var first: (BodyKit.SetVal, String)? = nil
                for d in days {
                    guard let log = L[d]?[ex.id]?.object else { continue }
                    let sets = log.filter { $0.key.hasPrefix("set") }.compactMap { BodyKit.parseSet($0.value.string) }
                    guard let top = sets.max(by: { score($0) < score($1) }) else { continue }
                    if first == nil { first = (top, d) }
                    if best == nil || score(top) > best!.1 { best = (top, score(top)) }
                }
                guard let b = best, let f = first, b.1 > score(f.0) else { continue }
                let bestText = ex.bw || b.0.w == nil ? "\(BodyKit.num(b.0.r)) in a row" : "\(BodyKit.num(b.0.w!)) \(ex.unit) × \(BodyKit.num(b.0.r))"
                let fromText = ex.bw || f.0.w == nil ? "up from \(BodyKit.num(f.0.r))" :
                    (f.0.w == b.0.w ? "up from \(BodyKit.num(f.0.r)) reps" : "up from \(BodyKit.num(f.0.w!)) in \(["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"][IL.month(f.1) - 1])")
                out.append((ex.name, bestText, fromText, b.1 / max(1, score(f.0))))
            }
        }
        return out.sorted { $0.3 > $1.3 }.prefix(3).map { ($0.0, $0.1, $0.2) }
    }
    private func score(_ v: BodyKit.SetVal) -> Double { v.w.map { $0 * (1 + min(v.r, 15) / 30) } ?? v.r }

    /// Save a workout typed as lines: "Bench press 3x8 80kg", "Pull-ups 3x6-10".
    func saveWorkout(id: String?, name: String, lines: [String]) {
        let before = gymRow?.get(BodyKit.tplKey) ?? .arr([])
        var all = before.array ?? []
        let old = id.flatMap { i in all.first { $0["id"]?.string == i } }
        let oldEx = old?["exercises"]?.array ?? []
        var exs: [JSON] = []
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            var nm = line, sets = 3, lo = 8, hi = 12, target = "", bw = true
            if let m = line.firstMatch(of: /(\d+)\s*[x×]\s*(\d+)(?:\s*[-–]\s*(\d+))?/) {
                sets = Int(m.1) ?? 3; lo = Int(m.2) ?? 8; hi = m.3.flatMap { Int($0) } ?? lo
                nm = String(line[..<m.range.lowerBound])
            }
            if let m = line.firstMatch(of: /(\d+(?:[.,]\d+)?)\s*(kg|lb)/.ignoresCase()) {
                target = m.1.replacingOccurrences(of: ",", with: ".") + m.2.lowercased(); bw = false
                if nm == line { nm = String(line[..<m.range.lowerBound]) }
            }
            nm = nm.trimmingCharacters(in: CharacterSet(charactersIn: " ,·-–@"))
            guard !nm.isEmpty else { continue }
            // keep the id (and so the history) of an exercise with the same name
            var e = oldEx.first { ($0["name"]?.string ?? "").lowercased() == nm.lowercased() }?.object ?? ["id": .str("ex_" + AppModel.newId())]
            e["name"] = .str(nm); e["sets"] = .num(Double(sets)); e["repMin"] = .num(Double(lo)); e["repMax"] = .num(Double(max(lo, hi)))
            e["target"] = .str(target); e["bw"] = .bool(bw)
            exs.append(.obj(e))
        }
        let nid = id ?? ("d_" + AppModel.newId())
        var day = old?.object ?? [:]
        day["id"] = .str(nid); day["name"] = .str(name.isEmpty ? "Workout" : name); day["exercises"] = .arr(exs)
        if let i = all.firstIndex(where: { $0["id"]?.string == nid }) { all[i] = .obj(day) } else { all.append(.obj(day)) }
        gymRow?.set(BodyKit.tplKey, .arr(all))
        offerUndo(old == nil ? "Workout added" : "Workout saved") { [weak self] in self?.gymRow?.set(BodyKit.tplKey, before) }
    }

    func removeWorkout(_ id: String) {
        let before = gymRow?.get(BodyKit.tplKey) ?? .arr([])
        gymRow?.set(BodyKit.tplKey, .arr((before.array ?? []).filter { $0["id"]?.string != id }))
        offerUndo("Workout removed") { [weak self] in self?.gymRow?.set(BodyKit.tplKey, before) }
    }

    /// A workout as the lines you'd type ("Bench press 3x6-8 80kg").
    func workoutLines(_ id: String) -> [String] {
        let d = (gymRow?.get(BodyKit.tplKey)?.array ?? []).first { $0["id"]?.string == id }
        return (d?["exercises"]?.array ?? []).compactMap { e in
            guard let n = e["name"]?.string else { return nil }
            let s = e["sets"]?.int ?? 3, lo = e["repMin"]?.int ?? 8, hi = e["repMax"]?.int ?? lo
            let t = e["target"]?.string ?? ""
            return "\(n) \(s)x\(lo)\(hi > lo ? "-\(hi)" : "")\(t.isEmpty ? "" : " " + t)"
        }
    }

    /// The gym in your routine is switched off: you're on a break.
    var gymPaused: Bool {
        let g = routine.filter { $0.name.lowercased().contains("gym") }
        return !g.isEmpty && g.allSatisfy { !$0.on }
    }
}

// MARK: food

extension AppModel {
    struct FoodEntry: Identifiable, Hashable {
        let id: String
        let name: String
        let kcal: Double?
        let protein: Double?
        let at: Double
        let raw: JSON
    }

    func foodEntries(_ dk: String) -> [FoodEntry] {
        _ = foodRow?.rev
        return (foodRow?.get("days")?[dk]?["entries"]?.array ?? []).compactMap { e in
            guard let id = e["id"]?.string, !(e["deleted"]?.truthy ?? false) else { return nil }
            return FoodEntry(id: id, name: e["name"]?.string ?? "Food", kcal: e["n"]?["kcal"]?.double, protein: e["n"]?["protein_g"]?.double,
                             at: e["at"]?.double ?? 0, raw: e)
        }.sorted { $0.at < $1.at }
    }

    var foodTargets: (kcal: Int?, protein: Int?) {
        _ = foodRow?.rev
        let c = foodRow?.get("custom")
        return (c?["kcal"]?.int, c?["protein_g"]?.int)
    }
    func setFoodTargets(kcal: Int?, protein: Int?) {
        var c = foodRow?.get("custom")?.object ?? [:]
        c["kcal"] = kcal.map { .num(Double($0)) } ?? .null
        c["protein_g"] = protein.map { .num(Double($0)) } ?? .null
        c["_at"] = .num((Date().timeIntervalSince1970 * 1000).rounded())
        foodRow?.set("custom", .obj(c))
    }

    private func putFood(_ dk: String, _ change: (inout [JSON]) -> Void) {
        var days = foodRow?.get("days")?.object ?? [:]
        var day = days[dk]?.object ?? [:]
        var list = day["entries"]?.array ?? []
        change(&list)
        day["entries"] = .arr(list)
        days[dk] = .obj(day)
        foodRow?.set("days", .obj(days))
    }

    private static func mealGroup() -> String {
        let h = IL.nowMin / 60
        return h < 11 ? "breakfast" : h < 16 ? "lunch" : h < 21 ? "dinner" : "snacks"
    }

    private func newFood(_ name: String, kcal: Double?, protein: Double?, extra: [String: JSON] = [:], src: String) -> JSON {
        let now = (IL.now.timeIntervalSince1970 * 1000).rounded()
        var n: [String: JSON] = [:]
        if let kcal { n["kcal"] = .num(kcal.rounded()) }
        if let protein { n["protein_g"] = .num((protein * 10).rounded() / 10) }
        for (k, v) in extra { n[k] = v }
        return .obj(["id": .str("e" + AppModel.newId()), "group": .str(Self.mealGroup()), "foodId": .null, "name": .str(name), "qty": 1, "unit": "serving",
                     "n": .obj(n), "src": .str(src), "at": .num(now), "updatedAt": .num(now)])
    }

    /// "2 eggs and toast" → the website's food AI works out what's in it. Without it, a rough
    /// guess (and you're told it's a guess). Returns a line to show under the box.
    @discardableResult
    func logFood(_ text: String) async -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        let dk = IL.today
        var items: [JSON] = []
        var note = ""
        if !demo, let token = try? await supa.validToken() {
            var r = URLRequest(url: Supa.site.appendingPathComponent("api/food"))
            r.httpMethod = "POST"
            r.timeoutInterval = 25
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = JSON.obj(["text": .str(t), "token": .str(token)]).data
            if let (d, _) = try? await URLSession.shared.data(for: r), let j = JSON.parse(d) {
                if j["ok"]?.truthy == true, let list = j["items"]?.array, !list.isEmpty {
                    items = list.map { it in
                        let nm = it["name"]?.string ?? t
                        let q = it["qty_desc"]?.string ?? ""
                        return newFood(q.isEmpty ? nm.prefix(1).uppercased() + nm.dropFirst() : "\(nm.prefix(1).uppercased() + nm.dropFirst()) (\(q))",
                                       kcal: it["kcal"]?.double, protein: it["protein_g"]?.double,
                                       extra: ["carbs_g": it["carbs_g"] ?? .null, "fat_g": it["fat_g"] ?? .null].filter { !$0.value.isNull }, src: "ai")
                    }
                } else { note = j["error"]?.string == "not-allowed" ? "The food AI isn’t on for your account, so this is a rough guess." : "Couldn’t reach the food AI, so this is a rough guess." }
            } else { note = "No connection, so this is a rough guess." }
        }
        if items.isEmpty {
            let g = BodyKit.guess(t)
            items = [newFood(t.prefix(1).uppercased() + t.dropFirst(), kcal: g?.kcal, protein: g?.protein, src: "guess")]
            if g == nil { note = demo ? "" : "Saved without calories: the app couldn’t tell." }
        }
        let ids = items.compactMap { $0["id"]?.string }
        putFood(dk) { $0.append(contentsOf: items) }
        offerUndo(items.count == 1 ? "Logged \(items[0]["name"]?.string ?? "food")" : "Logged \(items.count) foods") { [weak self] in
            self?.deleteFood(ids: ids, dk: dk, undoable: false)
        }
        return note
    }

    func eatAgain(_ e: FoodEntry) {
        let item = newFood(e.name, kcal: e.kcal, protein: e.protein, src: "again")
        let id = item["id"]?.string ?? ""
        putFood(IL.today) { $0.append(item) }
        offerUndo("Logged \(e.name)") { [weak self] in self?.deleteFood(ids: [id], dk: IL.today, undoable: false) }
    }

    /// Removed entries are marked deleted (so another device can't bring them back).
    func deleteFood(ids: [String], dk: String, undoable: Bool = true) {
        let now = JSON.num((Date().timeIntervalSince1970 * 1000).rounded())
        putFood(dk) { list in
            for i in list.indices where ids.contains(list[i]["id"]?.string ?? "") { list[i].set("deleted", true); list[i].set("updatedAt", now) }
        }
        if undoable {
            offerUndo("Deleted") { [weak self] in
                self?.putFood(dk) { list in
                    for i in list.indices where ids.contains(list[i]["id"]?.string ?? "") {
                        list[i].set("deleted", nil); list[i].set("updatedAt", .num((Date().timeIntervalSince1970 * 1000).rounded()))
                    }
                }
            }
        }
    }

    /// What you eat most (last 2 weeks), for one-tap "Again?".
    func foodFavourites() -> [FoodEntry] {
        var count: [String: (Int, FoodEntry)] = [:]
        for i in 0..<14 {
            for e in foodEntries(IL.add(IL.today, -i)) {
                let k = e.name.lowercased()
                count[k] = ((count[k]?.0 ?? 0) + 1, count[k]?.1 ?? e)
            }
        }
        return count.values.sorted { $0.0 > $1.0 }.prefix(3).map(\.1)
    }
}
