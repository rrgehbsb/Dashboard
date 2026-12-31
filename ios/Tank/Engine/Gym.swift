import Foundation
import SwiftUI

/// The gym, on the same row and keys as the website (uid:po-coach):
///  dashboard:gym:v1:template = [{id, name, exercises:[{id, name, sets, repMin, repMax, target:"80kg", bw?, unilateral?, gear?, rest?}]}]
///  dashboard:gym:v1:logs     = {"YYYY-MM-DD": {liftId: {set0:"80kg x 8", set0R…, t0: ms, nm, dn}}}
/// (gear, rest and t0… are Tank's own; the website carries them along.)
enum GymKey { static let template = "dashboard:gym:v1:template", logs = "dashboard:gym:v1:logs", active = "dashboard:gym:v1:activeDay" }

struct Lift: Identifiable, Hashable {
    let id: String
    var name: String
    var sets: Int
    var lo: Int
    var hi: Int
    var target: Double?
    var unit: String
    var gear: Gear
    var uni: Bool
    var rest: Int?          // seconds: how long you really rest after this one
    var raw: JSON = .obj([:])
    var body: Bool { gear == .body }

    init?(_ j: JSON) {
        guard let id = j["id"]?.string, let name = j["name"]?.string else { return nil }
        self.id = id; self.name = name; raw = j
        sets = min(12, max(1, j["sets"]?.int ?? 3))
        lo = max(1, j["repMin"]?.int ?? 8)
        hi = max(lo, j["repMax"]?.int ?? 12)
        let t = j["target"]?.string ?? ""
        target = Double(t.replacingOccurrences(of: ",", with: ".").filter { "0123456789.".contains($0) })
        unit = t.lowercased().contains("lb") ? "lb" : "kg"
        uni = j["unilateral"]?.truthy ?? false
        rest = j["rest"]?.int
        let g = j["gear"]?.string.flatMap(Gear.init) ?? Lifts.gear(name)
        gear = j["bw"]?.truthy == true ? .body : g == .body ? .machine : g
    }
    init(_ k: Known) {
        id = "ex_" + Base.newId(); name = k.name; sets = k.sets; lo = k.lo; hi = k.hi; gear = k.gear; unit = "kg"; uni = false
    }
    init(typed n: String) {
        if let k = Lifts.known(n) { self.init(k); return }
        self.init(Known(n, Lifts.gear(n), 3, 8, 12))
    }
    var json: JSON {
        var o = raw.object ?? [:]
        o["id"] = .str(id); o["name"] = .str(name); o["sets"] = .num(Double(sets)); o["repMin"] = .num(Double(lo)); o["repMax"] = .num(Double(hi))
        o["target"] = .str(body ? "" : target.map { "\(Gym.num($0))\(unit)" } ?? ""); o["bw"] = .bool(body); o["gear"] = .str(gear.rawValue)
        if let rest { o["rest"] = .num(Double(rest)) }
        return .obj(o)
    }
    /// One click of the ruler, and the next weight up when you've earned it.
    var step: Double { gear == .bar ? 2.5 : 0.5 }
    func up(_ w: Double) -> Double {
        switch gear {
        case .hands: w < 10 ? w + 1 : w.truncatingRemainder(dividingBy: 2.5) == 0 ? w + 2.5 : w + 2
        case .machine where w <= 12: w + 1.25
        default: w + 2.5
        }
    }
    var repText: String { lo == hi ? "\(sets) sets of \(lo)" : "\(sets) sets of \(lo) to \(hi)" }
}

struct Workout: Identifiable, Hashable {
    let id: String
    var name: String
    var lifts: [Lift]
    var raw: JSON = .obj([:])
    init(id: String = "d_" + Base.newId(), name: String, lifts: [Lift]) { self.id = id; self.name = name; self.lifts = lifts }
    init?(_ j: JSON) {
        guard let id = j["id"]?.string else { return nil }
        self.id = id; name = j["name"]?.string ?? "Workout"; raw = j
        lifts = (j["exercises"]?.array ?? []).compactMap(Lift.init)
    }
    var json: JSON {
        var o = raw.object ?? [:]
        o["id"] = .str(id); o["name"] = .str(name); o["exercises"] = .arr(lifts.map(\.json))
        return .obj(o)
    }
}

struct SetVal: Hashable { var w: Double?; var r: Double }

/// One lift on one day.
struct Past: Hashable {
    let dk: String
    var sets: [SetVal]
    /// How strong it was, so 80 kg for 8 can be compared with 85 for 5.
    var top: SetVal { sets.max { Gym.score($0) < Gym.score($1) } ?? SetVal(w: nil, r: 0) }
}

/// The set you're about to do.
struct Next: Equatable {
    let workout: Workout
    let lift: Lift
    let set: Int            // 0 = the first
    let w: Double?          // nil = your own weight
    let r: Int
}

struct Rest: Codable, Equatable {
    var from: Date
    var until: Date
    var lift: String        // the one you just did (it remembers how long you like to rest)
    var total: Double { until.timeIntervalSince(from) }
}

enum Gym {
    static func num(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(format: "%g", (d * 100).rounded() / 100) }
    static func score(_ v: SetVal) -> Double { v.w.map { $0 * (1 + min(v.r, 15) / 30) } ?? v.r }

    static func parse(_ s: String?) -> SetVal? {
        let raw = (s ?? "").trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty else { return nil }
        if let m = raw.firstMatch(of: /(\d+(?:[.,]\d+)?)\s*(?:kg|lb)?\s*[x×*]\s*(\d+(?:[.,]\d+)?)/.ignoresCase()) {
            return SetVal(w: Double(m.1.replacingOccurrences(of: ",", with: ".")), r: Double(m.2.replacingOccurrences(of: ",", with: ".")) ?? 0)
        }
        let nums = raw.matches(of: /\d+(?:\.\d+)?/).map { Double(raw[$0.range]) ?? 0 }
        return nums.count == 1 ? SetVal(w: nil, r: nums[0]) : nil
    }
    /// What the website writes: "80kg x 8", or just "9" for your own weight.
    static func text(_ l: Lift, _ v: SetVal) -> String { v.w.map { "\(num($0))\(l.unit) x \(num(v.r))" } ?? num(v.r) }

    /// Same day, same lift: the second side wins (as the website does).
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

    /// What to do this time, from what you did last time (the website's rules): every rep in the
    /// range → more weight, else one more rep. After three weeks away it starts where you stopped.
    static func plan(_ l: Lift, last: Past?, on dk: String) -> SetVal {
        guard let last, !last.sets.isEmpty else { return SetVal(w: l.body ? nil : l.target ?? Lifts.start(l.gear), r: Double(l.lo)) }
        let reps = last.sets.map(\.r), avg = reps.reduce(0, +) / Double(reps.count), away = IL.daysFrom(dk, to: last.dk) > 21
        let heavy = last.sets.compactMap(\.w).max()
        if l.body || heavy == nil {
            if away { return SetVal(w: nil, r: max(Double(l.lo), avg.rounded())) }
            return SetVal(w: nil, r: avg >= Double(l.lo) ? avg.rounded(.up) + 1 : Double(l.lo))
        }
        let w = heavy!
        if away { return SetVal(w: w, r: Double(l.lo)) }
        if avg >= Double(l.hi) { return SetVal(w: l.up(w), r: Double(l.lo)) }
        return SetVal(w: w, r: avg >= Double(l.lo) ? min(Double(l.hi), avg.rounded(.up) + 1) : Double(l.lo))
    }
    static func list(_ r: [Double]) -> String { ListFormatter.localizedString(byJoining: r.map(num)) }
}

extension TankModel {
    // MARK: what's there

    var workouts: [Workout] {
        _ = gym?.rev
        return (gym?.get(GymKey.template)?.array ?? []).compactMap(Workout.init)
    }
    private var logs: [String: JSON] { _ = gym?.rev; return gym?.get(GymKey.logs)?.object ?? [:] }

    /// Every day you did a lift, oldest first.
    func past(_ id: String) -> [Past] {
        let rev = gym?.rev ?? 0
        if let c = pastCache, c.rev == rev { return c.all[id] ?? [] }
        var all: [String: [Past]] = [:]
        for (dk, day) in logs.filter({ $0.key.count == 10 }).sorted(by: { $0.key < $1.key }) {
            for (lift, e) in day.object ?? [:] {
                let sets = cells(e).compactMap { $0 }
                if !sets.isEmpty { all[lift, default: []].append(Past(dk: dk, sets: sets)) }
            }
        }
        pastCache = (rev, all)
        return all[id] ?? []
    }
    private func cells(_ e: JSON?) -> [SetVal?] {
        guard let o = e?.object else { return [] }
        let n = o.keys.compactMap { k in k.hasPrefix("set") ? Int(k.dropFirst(3)) : nil }.max() ?? -1
        return n < 0 ? [] : (0...n).map { Gym.parse(o["set\($0)"]?.string) }
    }
    /// The sets of a lift in this workout, with gaps for the ones that are missing.
    func sets(_ l: Lift) -> [SetVal?] { cells(logs[gymDay]?[l.id]) }
    private func trained(_ w: Workout, _ dk: String) -> Bool { let d = logs[dk]; return w.lifts.contains { !cells(d?[$0.id]).compactMap { $0 }.isEmpty } }
    private func times(_ dk: String) -> [Double] {
        (logs[dk]?.object ?? [:]).values.flatMap { e in (e.object ?? [:]).compactMap { k, v in k.hasPrefix("t") && Int(k.dropFirst()) != nil ? v.double : nil } }.sorted()
    }

    /// The day this workout is written under: training past midnight still counts for the day it began.
    var gymDay: String {
        let t = IL.today
        guard IL.nowMin < 240, let last = times(IL.add(t, -1)).last, IL.now.timeIntervalSince1970 - last / 1000 < 7200 else { return t }
        return IL.add(t, -1)
    }

    /// Today's workout: the one you picked, else the one you're doing, else the one after your last.
    var workout: Workout? {
        let all = workouts
        guard !all.isEmpty else { return nil }
        if let p = spot.workout, let w = all.first(where: { $0.id == p }) { return w }
        let day = gymDay
        if let w = all.first(where: { trained($0, day) }) { return w }
        for dk in logs.keys.filter({ $0.count == 10 && $0 < day }).sorted().reversed() {
            if let i = all.firstIndex(where: { trained($0, dk) }) { return all[(i + 1) % all.count] }
        }
        return all.first { $0.id == gym?.get(GymKey.active)?.string } ?? all[0]
    }
    func finished(_ l: Lift) -> Bool { let s = sets(l); return s.count >= l.sets && !s.prefix(l.sets).contains { $0 == nil } }

    /// The set you're about to do. nil: no workout yet, or this one is done.
    var next: Next? {
        guard let w = workout, !quit else { return nil }
        if let id = spot.lift, let l = w.lifts.first(where: { $0.id == id }) { return next(l, w) }
        return w.lifts.first { !finished($0) }.map { next($0, w) }
    }
    func next(_ l: Lift, _ w: Workout) -> Next {
        let s = sets(l), i = s.firstIndex { $0 == nil } ?? s.count
        let plan = Gym.plan(l, last: lastTime(l), on: gymDay), mine = spot.turned[l.id]
        if l.body { return Next(workout: w, lift: l, set: i, w: nil, r: Int(mine ?? plan.r)) }
        let base = s.compactMap { $0?.w }.last ?? plan.w ?? Lifts.start(l.gear), kg = mine ?? base
        let r = plan.w.map { kg > $0 ? Double(l.lo) : kg < $0 ? Double(l.hi) : plan.r } ?? plan.r
        return Next(workout: w, lift: l, set: i, w: kg, r: Int(r))
    }
    func lastTime(_ l: Lift) -> Past? { let d = gymDay; return past(l.id).last { $0.dk < d } }

    /// Under the number: what to do, and why this weight.
    func says(_ n: Next) -> (todo: String, why: String) {
        let l = n.lift, of = n.set < l.sets ? "set \(n.set + 1) of \(l.sets)" : "one more set"
        let todo = l.body ? "\(of.prefix(1).uppercased())\(of.dropFirst())." : "\(n.r) \(n.r == 1 ? "rep" : "reps"), \(of)."
        guard let p = lastTime(l) else { return (todo, l.body ? "Turn it to how many you can do." : "First time: turn it to what you lift.") }
        let reps = Gym.list(p.sets.map(\.r)), heavy = p.sets.compactMap(\.w).max()
        if IL.daysFrom(gymDay, to: p.dk) > 21 { return (todo, "It’s been a while, so it starts where you stopped.") }
        guard let heavy, !l.body else { return (todo, "Last time \(reps).") }
        if let w = n.w, w == l.up(heavy), n.set == 0 { return (todo, "Up from \(Gym.num(heavy)): you got every rep last time.") }
        let same = Set(p.sets.compactMap(\.w)).count == 1
        return (todo, same ? "Last time \(Gym.num(heavy)) \(l.unit) for \(reps)." : "Last time up to \(Gym.num(heavy)) \(l.unit).")
    }

    // MARK: doing it

    private func write(_ dk: String, _ l: Lift, _ w: Workout, _ change: (inout [String: JSON]) -> Void) {
        var all = gym?.get(GymKey.logs)?.object ?? [:], day = all[dk]?.object ?? [:], e = day[l.id]?.object ?? [:]
        change(&e)
        e["nm"] = .str(l.name); e["dn"] = .str(w.name)
        day[l.id] = .obj(e); all[dk] = .obj(day)
        gym?.set(GymKey.logs, .obj(all))
    }

    /// The one big button: this set is done. It writes it down and starts the rest.
    func done() {
        guard let n = next, Date().timeIntervalSince(lastPress) > 0.7 else { return }
        lastPress = Date()
        let dk = gymDay, logsBefore = gym?.get(GymKey.logs) ?? .obj([:]), spotBefore = spot
        if times(dk).isEmpty { spot.workout = n.workout.id }
        write(dk, n.lift, n.workout) { e in
            let v = JSON.str(Gym.text(n.lift, SetVal(w: n.w, r: Double(n.r))))
            e["set\(n.set)"] = v; if n.lift.uni { e["set\(n.set)R"] = v }
            e["t\(n.set)"] = .num((IL.now.timeIntervalSince1970 * 1000).rounded())
        }
        if gym?.get(GymKey.active)?.string != n.workout.id { gym?.set(GymKey.active, .str(n.workout.id)) }
        spot.last = [n.lift.id, String(n.set)]
        if finished(n.lift) { spot.lift = nil }
        if next == nil { spot.rest = nil } else { startRest(after: n.lift) }
        offerUndo(n.w.map { "\(n.lift.name): \(Gym.num($0)) \(n.lift.unit) for \(n.r)" } ?? "\(n.lift.name): \(n.r)") { [weak self] in
            self?.gym?.set(GymKey.logs, logsBefore); self?.spot = spotBefore; self?.gymChanged()
        }
        gymChanged()
    }
    private func startRest(after l: Lift) {
        let t = Double(l.rest ?? restSeconds)
        spot.rest = Rest(from: Date(), until: Date().addingTimeInterval(t), lift: l.id)
    }
    /// The set you just did (so you can say you got one less).
    var lastSet: (lift: Lift, set: Int, val: SetVal)? {
        guard spot.last.count == 2, let i = Int(spot.last[1]), let l = workout?.lifts.first(where: { $0.id == spot.last[0] }), let v = sets(l)[safe: i] ?? nil else { return nil }
        return (l, i, v)
    }
    func fix(_ l: Lift, _ i: Int, _ v: SetVal?) {
        guard let w = workout else { return }
        write(gymDay, l, w) { e in
            let t = v.map { JSON.str(Gym.text(l, $0)) }
            e["set\(i)"] = t; if l.uni { e["set\(i)R"] = t }
            if v == nil { e["t\(i)"] = nil }
        }
        gymChanged()
    }
    /// Turned the ruler: that's the weight for the rest of this lift (or the reps, with your own weight).
    func turn(_ l: Lift, _ v: Double) { spot.turned[l.id] = v; gymChanged() }

    /// More or less rest. It's remembered for this lift.
    func setRest(_ left: Double) {
        guard var r = spot.rest else { return }
        r.until = Date().addingTimeInterval(max(0, left))
        if left < 1 { spot.rest = nil } else {
            spot.rest = r
            let t = Int((r.total / 15).rounded()) * 15
            if t >= 30, t <= 600 { change(r.lift) { $0.rest = t } }
        }
        gymChanged()
    }
    func rested() { withAnimation(Look.spring) { spot.rest = nil }; gymChanged() }
    var resting: Rest? { spot.rest.flatMap { $0.until > Date() ? $0 : nil } }

    /// "That's it for today", before everything is ticked.
    var quit: Bool { spot.stopped == gymDay }
    func stopHere(_ v: Bool) { spot.stopped = v ? gymDay : ""; spot.rest = nil; spot.lift = nil; gymChanged() }

    func pick(_ w: Workout) { spot.workout = w.id; spot.lift = nil; spot.stopped = ""; gymChanged() }
    func pick(_ l: Lift) { spot.lift = l.id; spot.stopped = ""; gymChanged() }

    // MARK: how it went

    struct Finish { var minutes: Int; var sets: Int; var news: [Lift] }
    /// Today's workout so far (nil: you haven't started).
    var finish: Finish? {
        guard let w = workout else { return nil }
        let day = gymDay, t = times(day)
        let n = w.lifts.reduce(0) { $0 + sets($1).compactMap { $0 }.count }
        guard n > 0 else { return nil }
        let mins = t.count > 1 ? Int(((t.last! - t[0]) / 60000).rounded()) + 1 : 0
        let news = w.lifts.filter { l in
            let all = past(l.id)
            guard let now = all.last(where: { $0.dk == day }), let was = all.filter({ $0.dk < day }).map({ Gym.score($0.top) }).max() else { return false }
            return Gym.score(now.top) > was
        }
        return Finish(minutes: mins, sets: n, news: news)
    }
    /// The lifts that came the furthest.
    var gains: [(lift: Lift, now: SetVal, was: SetVal)] {
        var seen = Set<String>()
        return workouts.flatMap(\.lifts).filter { seen.insert($0.id).inserted }.compactMap { l in
            let p = past(l.id)
            guard let first = p.first?.top, let best = p.map(\.top).max(by: { Gym.score($0) < Gym.score($1) }), Gym.score(best) > Gym.score(first) else { return nil }
            return (l, best, first)
        }.sorted { Gym.score($0.now) / max(1, Gym.score($0.was)) > Gym.score($1.now) / max(1, Gym.score($1.was)) }.prefix(4).map { $0 }
    }
    /// The last day you trained, before today.
    func lastDay(_ w: Workout) -> String? { let d = gymDay; return logs.keys.filter { $0.count == 10 && $0 < d && trained(w, $0) }.max() }

    // MARK: changing the plan

    func saveWorkouts(_ l: [Workout]) { gym?.set(GymKey.template, .arr(l.map(\.json))); gymChanged() }
    func save(_ w: Workout) {
        var all = workouts
        if let i = all.firstIndex(where: { $0.id == w.id }) { all[i] = w } else { all.append(w) }
        saveWorkouts(all)
    }
    func remove(_ w: Workout) {
        let before = workouts
        saveWorkouts(before.filter { $0.id != w.id })
        offerUndo("\(w.name) is gone") { [weak self] in self?.saveWorkouts(before) }
    }
    func change(_ lift: String, _ f: (inout Lift) -> Void) {
        var all = workouts
        for i in all.indices { for k in all[i].lifts.indices where all[i].lifts[k].id == lift { f(&all[i].lifts[k]) } }
        saveWorkouts(all)
    }
    /// A plan typed or pasted as lines: "Bench press 3x6-8 80kg".
    static func read(_ lines: String, keep old: [Lift] = []) -> [Lift] {
        lines.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            var name = line, sets: Int?, lo: Int?, hi: Int?, kg: Double?
            if let m = line.firstMatch(of: /(\d+)\s*[x×]\s*(\d+)(?:\s*[-–]\s*(\d+))?/) {
                sets = Int(m.1); lo = Int(m.2); hi = m.3.flatMap { Int($0) } ?? lo; name = String(line[..<m.range.lowerBound])
            }
            if let m = line.firstMatch(of: /(\d+(?:[.,]\d+)?)\s*(kg|lb)/.ignoresCase()) {
                kg = Double(m.1.replacingOccurrences(of: ",", with: ".")); if name == line { name = String(line[..<m.range.lowerBound]) }
            }
            name = name.trimmingCharacters(in: CharacterSet(charactersIn: " ,·-–@:•*").union(.whitespaces))
            guard !name.isEmpty else { return nil }
            var l = old.first { $0.name.lowercased() == name.lowercased() } ?? Lift(typed: name)
            if let sets { l.sets = min(12, max(1, sets)) }
            if let lo { l.lo = lo; l.hi = max(lo, hi ?? lo) }
            if let kg { l.target = kg; if l.body { l.gear = .machine } }
            return l
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
