import Foundation

/// Your trip settings, synced in uid:school → dashboard:school:v1:commute (the same key
/// the website uses, so both stay in step).
struct CommuteCfg {
    var setup = false
    var walk1 = 3      // home → bus stop
    var bus1 = 30      // only used when no bus stop is set
    var buffer = 5     // minutes on the platform before the train
    var lines = ["71", "72", "73", "74"]
    var stop: String? = nil
    var walkOnly = false
    var prefer = "auto" // auto | chadash | halicha | foot
    var manualDays: [Int: (start: Int, end: Int, by: Int?)] = [:]
    var offUntil: String? = nil
    var raw: JSON = .obj([:])

    static let key = "dashboard:school:v1:commute"

    init() {}
    init(_ j: JSON?) {
        guard let j, j.object != nil else { return }
        raw = j
        setup = j["setup"]?.truthy ?? false
        let L = j["legs"]
        walk1 = L?["walk1"]?.int ?? 3
        bus1 = L?["bus1"]?.int ?? 30
        buffer = L?["buffer"]?.int ?? 5
        let h = j["home"]
        if let ls = h?["lines"]?.array?.compactMap({ $0.string }), !ls.isEmpty { lines = ls }
        stop = h?["stop"]?.string
        walkOnly = j["hz"]?["mode"]?.string == "walk"
        prefer = j["hz"]?["prefer"]?.string ?? (walkOnly ? "foot" : "auto")
        if !["auto", "chadash", "halicha", "foot"].contains(prefer) { prefer = "auto" }
        for (k, v) in j["days"]?.object ?? [:] {
            if let wd = Int(k), let s = IL.tm(v["start"]?.string) {
                manualDays[wd] = (s, IL.tm(v["end"]?.string) ?? 14 * 60, IL.tm(v["by"]?.string))
            }
        }
        offUntil = j["offUntil"]?.string
    }

    /// Back to JSON, keeping every field the website added.
    var json: JSON {
        var o = raw.object ?? [:]
        o["setup"] = .bool(setup)
        var legs = o["legs"]?.object ?? [:]
        legs["walk1"] = .num(Double(walk1)); legs["bus1"] = .num(Double(bus1)); legs["buffer"] = .num(Double(buffer))
        for (k, v) in [("wait2", 5), ("bus2", 3), ("walk2", 8)] where legs[k] == nil { legs[k] = .num(Double(v)) }
        o["legs"] = .obj(legs)
        var home = o["home"]?.object ?? [:]
        home["lines"] = .arr(lines.map { .str($0) })
        home["stop"] = stop.map { .str($0) } ?? .null
        o["home"] = .obj(home)
        var hz = o["hz"]?.object ?? [:]
        hz["mode"] = .str(walkOnly ? "walk" : "auto")
        hz["prefer"] = .str(prefer)
        o["hz"] = .obj(hz)
        if o["days"] == nil {
            var d: [String: JSON] = [:]
            for wd in 0...4 { d[String(wd)] = .obj(["start": "08:00", "end": "14:00", "by": .null]) }
            o["days"] = .obj(d)
        }
        return .obj(o)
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

/// One way to make a trip: the bus, the train and the walk/bus in Herzliya.
struct Way: Identifiable, Hashable {
    var id: String { "\(train.dep)|\(bus?.line ?? "-")|\(bus?.at ?? -1)" }
    let leave: Int                  // leave home (morning) / leave school (afternoon)
    let bus: Transit.Trip?          // your Rosh HaAyin bus
    let busSafe: Int?               // minutes you'd usually have on the platform (morning)
    let busUsualLate: Int?
    let train: Transit.Train
    let hzKind: String              // chadash | halicha | foot
    let hzNick: String
    let hzBus: Transit.Trip?
    let arrive: Int                 // at school (morning) / at home (afternoon)
    let ok: Bool                    // morning: there by your "arrive by" time

    static func == (a: Way, b: Way) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct TripPlan {
    let dir: String          // "to" | "home"
    let dk: String
    let times: DayTimes
    let ways: [Way]
    let suggested: Int
    let chosen: Int
    var pick: Way { ways[chosen] }
    var changed: Bool { chosen != suggested }
}

@MainActor
enum Planner {
    /// Morning: be at school by `by` (first lesson, or later if you may be late).
    static func morning(_ T: Transit, _ c: CommuteCfg, dk: String, times: DayTimes, choice: JSON?) -> TripPlan? {
        guard T.loaded else { return nil }
        let wd = IL.weekday(dk), by = times.by
        let prefer = c.walkOnly ? "foot" : (choice?["hz"]?.string ?? c.prefer)
        let trains = T.trains("toHerzliya", wd).map { t -> (Transit.Train, Transit.HzLeg) in (t, T.hzArrive(wd, arr: t.arr, prefer: prefer)) }
            .filter { $0.1.arrive <= by + 90 }
        guard !trains.isEmpty else { return nil }
        // the buses from your stop that reach the station
        let conns: [(Transit.Route, Int, Int)] = c.stop.map { stop in
            T.homeRoutes("to", lines: c.lines).compactMap { r in r.stops.firstIndex(of: stop).map { (r, $0, r.stops.count - 1) } }
        } ?? []
        let allBuses = conns.flatMap { T.tripsOf($0.0, wd, $0.1, $0.2) }.sorted { $0.at < $1.at }

        func busesFor(_ t: Transit.Train) -> [(trip: Transit.Trip, safe: Int, usual: Int?, ok: Bool, risky: Bool)] {
            allBuses.filter { $0.off + Transit.platform <= t.dep && $0.off >= t.dep - 80 }.map { b in
                let late = T.lateness(b.line, b.off)
                let spare = t.dep - (b.off + late.safe + Transit.platform)
                return (b, spare, late.usual, spare >= c.buffer, spare < 0)
            }
        }
        func way(_ t: Transit.Train, _ h: Transit.HzLeg, busAt: Int? = nil, busLine: String? = nil) -> Way {
            let bs = busesFor(t)
            var pick = bs.lastIndex { $0.ok } ?? bs.lastIndex { !$0.risky } ?? (bs.isEmpty ? nil : bs.count - 1)
            if let busAt, let i = bs.firstIndex(where: { $0.trip.at == busAt && (busLine == nil || $0.trip.line == busLine) }) { pick = i }
            let b = pick.map { bs[$0] }
            let leave = b.map { $0.trip.at - c.walk1 } ?? (t.dep - c.buffer - Transit.lateDefault - Transit.platform - c.bus1 - c.walk1)
            return Way(leave: leave, bus: b?.trip, busSafe: b?.safe, busUsualLate: b?.usual, train: t, hzKind: h.kind, hzNick: h.nick,
                       hzBus: h.bus?.trip, arrive: h.arrive, ok: h.arrive <= by)
        }
        var ways = trains.map { way($0.0, $0.1) }
        var sug = ways.lastIndex { $0.ok } ?? 0
        var chosen = sug
        if let ct = choice?["train"]?.int, let i = ways.firstIndex(where: { $0.train.dep == ct }) {
            chosen = i
            if let ba = choice?["bus"]?.int { ways[i] = way(trains[i].0, trains[i].1, busAt: ba, busLine: choice?["busLine"]?.string) }
        }
        // keep the list short: a few around the suggestion
        let lo = max(0, min(sug, chosen) - 3), hi = min(ways.count - 1, max(sug, chosen) + 2)
        ways = Array(ways[lo...hi])
        sug -= lo; chosen -= lo
        return TripPlan(dir: "to", dk: dk, times: times, ways: ways, suggested: sug, chosen: chosen)
    }

    /// Afternoon: the first train you can make after school, then the first bus home.
    static func afternoon(_ T: Transit, _ c: CommuteCfg, dk: String, times: DayTimes, end: Int, choice: JSON?) -> TripPlan? {
        guard T.loaded else { return nil }
        let wd = IL.weekday(dk)
        let homeLL = c.stop.flatMap { T.ll($0) }
        var homeBack: [Transit.Trip] = []
        if let homeLL {
            for r in T.homeRoutes("from", lines: c.lines) {
                var best: (j: Int, d: Double)? = nil
                for (j, s) in r.stops.enumerated() where j > 0 {
                    guard let l = T.ll(s) else { continue }
                    let d = Transit.dist(l, homeLL)
                    if d <= 400 && (best == nil || d < best!.d) { best = (j, d) }
                }
                if let b = best { homeBack += T.tripsOf(r, wd, 0, b.j) }
            }
            homeBack.sort { $0.at < $1.at }
        }
        var ways: [Way] = []
        for t in T.trains("toRoshHaAyin", wd) {
            guard let h = T.hzLeave(wd, end: end, dep: t.dep, walkOnly: c.walkOnly) else { continue }
            var bus = homeBack.first { $0.at >= t.arr + 4 && $0.at <= t.arr + 60 }
            if let ct = choice?["train"]?.int, ct == t.dep, let ba = choice?["bus"]?.int,
               let b = homeBack.first(where: { $0.at == ba && $0.at >= t.arr + 2 && (choice?["busLine"]?.string == nil || $0.line == choice?["busLine"]?.string) }) { bus = b }
            let home = bus.map { $0.off + c.walk1 } ?? (t.arr + 5 + c.bus1 + c.walk1)
            ways.append(Way(leave: h.leave, bus: bus, busSafe: nil, busUsualLate: nil, train: t, hzKind: h.bus == nil ? "foot" : "bus",
                            hzNick: "", hzBus: h.bus, arrive: home, ok: true))
            if ways.count >= 6 { break }
        }
        guard !ways.isEmpty else { return nil }
        var chosen = 0
        if let ct = choice?["train"]?.int, let i = ways.firstIndex(where: { $0.train.dep == ct }) { chosen = i }
        return TripPlan(dir: "home", dk: dk, times: times, ways: ways, suggested: 0, chosen: chosen)
    }
}
