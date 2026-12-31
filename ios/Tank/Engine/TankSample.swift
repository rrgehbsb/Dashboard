import Foundation

/// Made-up training and food for `-demo YES` (nothing here belongs to anyone).
@MainActor
enum TankSample {
    static func fill(_ m: TankModel) {
        let fresh = UserDefaults.standard.bool(forKey: "demoNew")
        m.sample("settings", fresh ? ["name": "Sam"] : ["name": "Sam", "tickRoutine": .arr([.obj(["id": "r1", "name": "Gym", "days": .arr([0, 1, 3, 4]), "start": "17:30", "end": "19:00", "on": true])])])
        m.sample("po-coach", fresh ? [:] : gym())
        m.sample("food", fresh ? [:] : food())
    }

    // start weight for each lift in the sample plan
    private static let plan: [(String, [(String, Double)])] = [
        ("Push", [("Bench press", 65), ("Incline dumbbell press", 18), ("Lateral raise", 7), ("Triceps pushdown", 20)]),
        ("Pull", [("Pull-ups", 0), ("Barbell row", 50), ("Face pull", 15), ("Biceps curl", 10)]),
        ("Legs", [("Squat", 75), ("Romanian deadlift", 60), ("Leg curl", 30), ("Calf raise", 40)])
    ]
    private static func gym() -> [String: JSON] {
        let days = plan.enumerated().map { i, d in
            Workout(id: "d\(i)", name: d.0, lifts: d.1.enumerated().map { k, x in
                var j = Lift(Lifts.known(x.0)!).json; j.set("id", .str("x\(i)\(k)")); return Lift(j)!
            })
        }
        var logs: [String: JSON] = [:], last: [String: Past] = [:]
        // three times a week for three months, ending two days ago (so today is the first workout again)
        let n = 39
        for s in 0..<n {
            let w = days[s % 3], ago = 2 + Int((Double(n - 1 - s) * 7 / 3).rounded()), dk = IL.add(IL.today, -ago)
            var day: [String: JSON] = [:]
            for (k, l) in w.lifts.enumerated() {
                var p = Gym.plan(l, last: last[l.id], on: dk)
                if last[l.id] == nil { p.w = l.body ? nil : plan[s % 3].1[k].1; if l.body { p.r = 5 } }
                // most days it goes well, now and then the last set is short
                let good = (s * 7 + k * 5) % 4 != 1
                let r = l.body ? [p.r, p.r - 1, p.r - (good ? 1 : 2)] : [p.r, p.r, good ? p.r : p.r - 1]
                var sets = r.map { SetVal(w: p.w, r: max(1, $0)) }
                if s >= n - 3, l.name == "Bench press" { sets = [8, 8, 8].map { SetVal(w: 80, r: $0) } }
                last[l.id] = Past(dk: dk, sets: sets)
                var e: [String: JSON] = ["nm": .str(l.name), "dn": .str(w.name)]
                for (i, v) in sets.enumerated() {
                    e["set\(i)"] = .str(Gym.text(l, v))
                    e["t\(i)"] = .num(IL.date(dk, 1055 + k * 12 + i * 3).timeIntervalSince1970 * 1000)
                }
                day[l.id] = .obj(e)
            }
            logs[dk] = .obj(day)
        }
        return [GymKey.template: .arr(days.map(\.json)), GymKey.logs: .obj(logs)]
    }

    private static func food() -> [String: JSON] {
        var days: [String: JSON] = [:]
        let menu: [(String, Double, Double, Int)] = [("Oatmeal with banana", 380, 12, 425), ("Chicken pita", 620, 42, 730), ("Protein shake", 160, 30, 1000),
                                                     ("Schnitzel, rice and salad", 740, 41, 1170), ("Yogurt with granola", 290, 16, 1290)]
        for i in 0..<16 {
            let dk = IL.add(IL.today, -i)
            var l = menu
            if i % 3 == 1 { l[3] = ("Pasta with tuna", 690, 44, 1185) }
            if i % 4 == 2 { l[1] = ("Shawarma in a pita", 710, 41, 790) }
            if i == 0 { l = l.filter { $0.3 <= IL.nowMin } }
            days[dk] = .obj(["entries": .arr(l.enumerated().map { k, f in
                let at = JSON.num((IL.date(dk, f.3 + (i * 7) % 20).timeIntervalSince1970 * 1000).rounded())
                return .obj(["id": .str("f\(i)-\(k)"), "group": .str(Meals.group(f.3)), "name": .str(f.0), "qty": 1, "unit": "serving",
                             "n": .obj(["kcal": .num(f.1), "protein_g": .num(f.2)]), "src": "ai", "at": at, "updatedAt": at])
            })])
        }
        return ["days": .obj(days), "custom": .obj(["kcal": 2600, "protein_g": 130, "_at": 1])]
    }

    /// What Claude would say.
    static func answer(_ s: String) -> [(String, Double, Double)] {
        if s == "Your photo" { return [("Schnitzel, 1 piece", 410, 32), ("Rice, 1 cup", 205, 4), ("Chopped salad", 90, 2)] }
        let parts = s.lowercased().replacingOccurrences(of: ",", with: " and ").components(separatedBy: " and ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.map { p in let g = Meals.guess(p); return (p.prefix(1).uppercased() + p.dropFirst(), g?.kcal ?? 240, g?.protein ?? 8) }
    }
}
