import Foundation
import SwiftUI

/// Food, on the same row as the website (uid:food):
///  days = {"YYYY-MM-DD": {entries:[{id, group, foodId, name, qty, unit, n:{kcal, protein_g…}, src, at, updatedAt, deleted?}]}}
///  custom = {kcal?, protein_g?, _at}
struct Bite: Identifiable, Hashable {
    let id: String
    let name: String
    let kcal: Double?
    let protein: Double?
    let at: Double          // ms
    let raw: JSON
    var minute: Int { IL.minutes(Date(timeIntervalSince1970: at / 1000)) }
}

struct Goal: Equatable { var kcal: Int?; var protein: Int? }

/// Something you ate that's still being worked out.
struct Cooking: Identifiable, Equatable { let id = UUID(); let text: String }

enum Meals {
    /// Days merge food by food (by id, the newer edit wins).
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

    // What common food has in it, for when Claude can't be asked: calories and protein of one.
    private static let rough: [(words: [String], kcal: Double, protein: Double)] = [
        (["egg", "ביצ"], 78, 6), (["toast", "טוסט"], 80, 3), (["bread", "לחם"], 80, 3), (["rice", "אורז"], 200, 4), (["chicken", "עוף"], 250, 35), (["pasta", "פסטה"], 350, 12),
        (["banana", "בננ"], 105, 1), (["apple", "תפוח"], 95, 0), (["yogurt", "יוגורט"], 150, 12), (["milk", "חלב"], 120, 8), (["oat", "שיבולת"], 300, 10), (["pita", "פית"], 165, 5),
        (["hummus", "חומוס"], 180, 6), (["schnitzel", "שניצל"], 400, 30), (["salad", "סלט"], 100, 2), (["pizza", "פיצ"], 285, 12), (["burger", "המבורגר"], 500, 25),
        (["shake", "שייק"], 160, 30), (["coffee", "קפה"], 60, 3), (["cheese", "גבינ"], 110, 7), (["tuna", "טונ"], 120, 26), (["falafel", "פלאפל"], 330, 13),
        (["shawarma", "שווארמה"], 600, 40), (["cereal", "קורנפלקס"], 200, 5), (["sandwich", "כריך"], 350, 15), (["steak", "סטייק"], 450, 45), (["fish", "דג"], 250, 30),
        (["fries", "chips", "צ׳יפס", "ציפס"], 365, 4), (["croissant", "קרואסון"], 230, 5), (["avocado", "אבוקדו"], 160, 2), (["cottage", "קוטג"], 200, 22), (["almond", "nuts", "שקד", "אגוז"], 170, 6),
        (["potato", "תפוח אדמה"], 160, 4), (["beef", "בשר"], 300, 28), (["salmon", "סלמון"], 280, 30), (["chocolate", "שוקולד"], 220, 3), (["ice cream", "גליד"], 210, 4), (["cookie", "עוגי"], 80, 1)
    ]
    static func guess(_ text: String) -> (kcal: Double, protein: Double)? {
        let t = text.lowercased()
        var k = 0.0, p = 0.0
        for f in rough {
            guard let w = f.words.first(where: { t.contains($0) }) else { continue }
            var n = 1.0
            if let r = try? Regex("(\\d+(?:[.,]\\d+)?)\\s*(?:x\\s*)?\(NSRegularExpression.escapedPattern(for: w))"), let m = t.firstMatch(of: r), let s = m.output[1].substring, let v = Double(s.replacingOccurrences(of: ",", with: ".")), v <= 30 { n = v }
            k += f.kcal * n; p += f.protein * n
        }
        return k > 0 ? (k, p) : nil
    }
    static func group(_ m: Int) -> String { m < 660 ? "breakfast" : m < 960 ? "lunch" : m < 1260 ? "dinner" : "snacks" }
}

extension TankModel {
    // MARK: what you ate

    func bites(_ dk: String) -> [Bite] {
        _ = food?.rev
        return (food?.get("days")?[dk]?["entries"]?.array ?? []).compactMap { e in
            guard let id = e["id"]?.string, !(e["deleted"]?.truthy ?? false) else { return nil }
            return Bite(id: id, name: e["name"]?.string ?? "Food", kcal: e["n"]?["kcal"]?.double, protein: e["n"]?["protein_g"]?.double, at: e["at"]?.double ?? 0, raw: e)
        }.sorted { $0.at < $1.at }
    }
    func eaten(_ dk: String) -> (kcal: Double, protein: Double) {
        bites(dk).reduce((0, 0)) { ($0.0 + ($1.kcal ?? 0), $0.1 + ($1.protein ?? 0)) }
    }
    /// The days before today with something in them, newest first.
    var fedDays: [String] {
        _ = food?.rev
        let t = IL.today
        return (food?.get("days")?.object ?? [:]).keys.filter { $0 < t && !bites($0).isEmpty }.sorted(by: >)
    }

    var goal: Goal {
        _ = food?.rev
        let c = food?.get("custom"), k = c?["kcal"]?.int, p = c?["protein_g"]?.int
        return Goal(kcal: (k ?? 0) > 0 ? k : nil, protein: (p ?? 0) > 0 ? p : nil)
    }
    func setGoal(_ g: Goal) {
        var c = food?.get("custom")?.object ?? [:]
        c["kcal"] = g.kcal.map { .num(Double($0)) } ?? .null
        c["protein_g"] = g.protein.map { .num(Double($0)) } ?? .null
        c["_at"] = .num(Base.ms)
        food?.set("custom", .obj(c))
        TankSnap.soon(self)
    }

    // MARK: adding

    private func put(_ dk: String, _ change: (inout [JSON]) -> Void) {
        var days = food?.get("days")?.object ?? [:], day = days[dk]?.object ?? [:], list = day["entries"]?.array ?? []
        change(&list)
        day["entries"] = .arr(list); days[dk] = .obj(day)
        food?.set("days", .obj(days))
        TankSnap.soon(self)
    }
    private func item(_ name: String, kcal: Double?, protein: Double?, extra: [String: JSON] = [:], src: String, dk: String) -> JSON {
        // yesterday's dinner, added today, sits at the end of yesterday
        let t = dk == IL.today ? IL.now : IL.date(dk, 1200), at = JSON.num((t.timeIntervalSince1970 * 1000).rounded())
        var n = extra.filter { !$0.value.isNull }
        if let kcal { n["kcal"] = .num(kcal.rounded()) }
        if let protein { n["protein_g"] = .num((protein * 10).rounded() / 10) }
        return .obj(["id": .str("e" + Base.newId()), "group": .str(Meals.group(IL.minutes(t))), "foodId": .null, "name": .str(name), "qty": 1, "unit": "serving",
                     "n": .obj(n), "src": .str(src), "at": at, "updatedAt": .num(Base.ms)])
    }
    private func add(_ items: [JSON], to dk: String) {
        let ids = items.compactMap { $0["id"]?.string }
        withAnimation(Look.spring) { put(dk) { $0.append(contentsOf: items) } }
        Buzz.done()
        let one = items.count == 1 ? items[0]["name"]?.string : nil
        offerUndo(one.map { "Added \($0.hasPrefix("About ") ? "a" + $0.dropFirst() : $0)" } ?? "Added \(items.count) things") { [weak self] in self?.delete(ids, dk, undo: false) }
    }
    private static func nice(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    /// "2 eggs and toast": Claude works out what's in it. Without Claude it's a rough guess, and it says so.
    func eat(_ text: String, on dk: String = IL.today) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        await cook(t, ["text": .str(t)], on: dk) { [self] why in
            let g = Meals.guess(t)
            foodNote = g == nil ? "Saved without calories. \(why)" : "A rough guess. \(why)"
            return [item(Self.nice(t), kcal: g?.kcal, protein: g?.protein, src: "guess", dk: dk)]
        }
    }
    /// A photo of the plate.
    func eat(photo: Data, on dk: String = IL.today) async {
        await cook("Your photo", ["image": .str(photo.base64EncodedString())], on: dk) { [self] why in
            foodNote = "The photo didn’t work. \(why)"; return []
        }
    }
    private func cook(_ label: String, _ ask: [String: JSON], on dk: String, else plan: (String) -> [JSON]) async {
        let c = Cooking(text: label)
        withAnimation(Look.quick) { cooking.append(c); foodNote = nil }
        defer { withAnimation(Look.quick) { cooking.removeAll { $0.id == c.id } } }
        var items: [JSON] = [], why = ""
        if demo {
            try? await Task.sleep(nanoseconds: 900_000_000)
            items = TankSample.answer(label).map { item($0.0, kcal: $0.1, protein: $0.2, src: "ai", dk: dk) }
        } else {
            do {
                var r = URLRequest(url: Supa.site.appendingPathComponent("api/food"))
                r.httpMethod = "POST"; r.timeoutInterval = 45
                r.setValue("application/json", forHTTPHeaderField: "Content-Type")
                r.httpBody = JSON.obj(ask.merging(["token": .str(try await supa.validToken())]) { a, _ in a }).data
                let (d, _) = try await URLSession.shared.data(for: r)
                let j = JSON.parse(d)
                if j?["ok"]?.truthy == true, let l = j?["items"]?.array, !l.isEmpty {
                    items = l.map { it in
                        let q = it["qty_desc"]?.string ?? "", n = Self.nice(it["name"]?.string ?? label)
                        return item(q.isEmpty || n.lowercased().contains(q.lowercased()) ? n : "\(n), \(q)", kcal: it["kcal"]?.double, protein: it["protein_g"]?.double,
                                    extra: ["carbs_g": it["carbs_g"] ?? .null, "fat_g": it["fat_g"] ?? .null], src: "ai", dk: dk)
                    }
                } else {
                    why = switch j?["error"]?.string {
                    case "not-allowed": "Claude isn’t switched on for this account."
                    case "budget": "The money for Claude is used up."
                    case "nofood": "Claude didn’t see any food in it."
                    default: "Claude couldn’t answer."
                    }
                }
            } catch { why = "There’s no connection." }
        }
        if items.isEmpty { items = plan(why) }
        if !items.isEmpty { add(items, to: dk) }
    }
    /// An amount off the ruler, or something from a barcode.
    func eat(_ name: String, kcal: Double, protein: Double?, extra: [String: JSON] = [:], src: String, on dk: String = IL.today) {
        add([item(name, kcal: kcal, protein: protein, extra: extra, src: src, dk: dk)], to: dk)
    }
    func eatAgain(_ b: Bite, on dk: String = IL.today) {
        var extra = b.raw["n"]?.object ?? [:]
        extra["kcal"] = nil; extra["protein_g"] = nil
        add([item(b.name, kcal: b.kcal, protein: b.protein, extra: extra, src: "again", dk: dk)], to: dk)
    }

    // MARK: fixing

    /// Deleted food is only marked, so another device can't bring it back.
    func delete(_ ids: [String], _ dk: String, undo: Bool = true) {
        mark(ids, dk) { $0.set("deleted", true) }
        guard undo else { return }
        offerUndo("Deleted") { [weak self] in self?.mark(ids, dk) { $0.set("deleted", nil) } }
    }
    func fix(_ b: Bite, _ dk: String, kcal: Double? = nil, protein: Double? = nil) {
        mark([b.id], dk) { e in
            var n = e["n"]?.object ?? [:]
            if let kcal { n["kcal"] = .num(kcal) }
            if let protein { n["protein_g"] = .num(protein) }
            e.set("n", .obj(n))
        }
    }
    private func mark(_ ids: [String], _ dk: String, _ f: (inout JSON) -> Void) {
        withAnimation(Look.spring) {
            put(dk) { l in for i in l.indices where ids.contains(l[i]["id"]?.string ?? "") { f(&l[i]); l[i].set("updatedAt", .num(Base.ms)) } }
        }
    }

    /// What you eat most at this time of day, for one tap.
    func usual(_ max: Int = 4) -> [Bite] {
        let now = IL.nowMin
        var count: [String: (n: Double, b: Bite)] = [:]
        for i in 1...21 {
            for b in bites(IL.add(IL.today, -i)) where b.kcal != nil && b.raw["src"]?.string != "ruler" {
                let k = b.name.lowercased(), near = abs(b.minute - now) < 120
                count[k] = ((count[k]?.n ?? 0) + (near ? 2 : 1), count[k]?.b ?? b)
            }
        }
        // not what you already had today
        let had = Set(bites(IL.today).map { $0.name.lowercased() })
        return count.filter { !had.contains($0.key) }.values.sorted { ($0.n, $0.b.at) > ($1.n, $1.b.at) }.prefix(max).map(\.b)
    }
}
