import Foundation
import Observation

/// Timetables (from the Ministry of Transport feed, refreshed by the website's bot):
///   rail.json   Rosh HaAyin North <-> Herzliya trains per weekday
///   bus.json    Rosh HaAyin lines 71–74 and the buses around Herzliya station
///   delays.json how late 71–74 usually are, by hour
/// Live arrivals come from the website's /api/transit (the Ministry's real-time feed).
@MainActor @Observable
final class Transit {
    struct Train: Hashable { let dep: Int; let arr: Int; let no: String }
    struct Stop { let name: String; let lat: Double; let lon: Double; let city: String }
    struct Route: Decodable {
        let id: String
        let line: String
        let agency: String
        let to: String
        let stops: [String]
        let pats: [[Int]]
        let days: [String: [[Int]]]
    }
    struct Trip: Hashable {
        let line: String
        let route: String
        let origin: Int   // scheduled start at the line's first stop
        let at: Int       // at the stop you get on
        let off: Int      // at the stop you get off
        var from: String = ""
        var to: String = ""
    }
    struct Lateness { let usual: Int?; let safe: Int; let known: Bool }
    struct Live { let eta: Int; let tracked: Bool; let delay: Int }

    private(set) var loaded = false
    private(set) var rail: [String: [Int: [Train]]] = [:]
    private(set) var stops: [String: Stop] = [:]
    private(set) var routes: [Route] = []
    private var delays: [String: [String: [Double]]] = [:]
    private(set) var liveStops: [String: [[String: JSON]]] = [:]
    private(set) var liveAt: Date? = nil
    private(set) var liveFailed = false

    static let rhStation = "17094", hzStation = "17034"
    static let hzLL = (32.163558, 34.817406)
    static let platform = 2
    static let lateDefault = 3

    // MARK: loading (cached on the phone, refreshed twice a day)

    /// What's saved on the phone, before any internet: the first thing you see must already be right.
    func warm() {
        guard !loaded else { return }
        var blobs: [String: Data] = [:]
        for n in names { if let d = Self.cached(n) { blobs[n] = d } }
        if blobs["rail"] != nil && blobs["bus"] != nil { apply(blobs) }
    }
    private let names = ["rail", "bus", "delays"]

    func load() async {
        warm()
        var blobs: [String: Data] = [:]
        let stale = names.contains { Self.age($0) > 12 * 3600 }
        if !loaded || stale {
            await withTaskGroup(of: (String, Data?).self) { g in
                for n in names {
                    g.addTask {
                        var r = URLRequest(url: Supa.site.appendingPathComponent("v3/data/\(n).json"))
                        r.timeoutInterval = 20
                        r.cachePolicy = .reloadIgnoringLocalCacheData
                        guard let (d, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return (n, nil) }
                        return (n, d)
                    }
                }
                for await (n, d) in g where d != nil {
                    blobs[n] = d
                    Self.store(n, d!)
                }
            }
            if !blobs.isEmpty { apply(blobs) }
        }
    }

    private func apply(_ blobs: [String: Data]) {
        if let d = blobs["rail"], let j = JSON.parse(d) {
            var out: [String: [Int: [Train]]] = [:]
            for dir in ["toHerzliya", "toRoshHaAyin"] {
                var byDay: [Int: [Train]] = [:]
                for (wd, list) in j[dir]?.object ?? [:] {
                    byDay[Int(wd) ?? 0] = (list.array ?? []).compactMap { x in
                        guard let a = x.array, a.count >= 2, let dep = IL.tm(a[0].string), let arr = IL.tm(a[1].string) else { return nil }
                        return Train(dep: dep, arr: arr, no: a.count > 2 ? a[2].string ?? "" : "")
                    }
                }
                out[dir] = byDay
            }
            rail = out
        }
        if let d = blobs["bus"] {
            struct BusFile: Decodable { let stops: [String: [JSON]]; let routes: [Route] }
            if let b = try? JSONDecoder().decode(BusFile.self, from: d) {
                var s: [String: Stop] = [:]
                for (code, v) in b.stops where v.count >= 3 {
                    s[code] = Stop(name: v[0].string ?? code, lat: v[1].double ?? 0, lon: v[2].double ?? 0, city: v.count > 3 ? v[3].string ?? "" : "")
                }
                stops = s
                routes = b.routes
                hzCache = [:]
                nearCache = [:]
            }
        }
        if let d = blobs["delays"], let j = JSON.parse(d), let lines = j["lines"]?.object {
            var out: [String: [String: [Double]]] = [:]
            for (line, hours) in lines {
                var h: [String: [Double]] = [:]
                for (k, v) in hours.object ?? [:] { h[k] = (v.array ?? []).compactMap { $0.double } }
                out[line] = h
            }
            delays = out
        }
        loaded = !rail.isEmpty && !routes.isEmpty
    }

    nonisolated private static func cacheURL(_ n: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("tt-\(n).json")
    }
    nonisolated private static func store(_ n: String, _ d: Data) { try? d.write(to: cacheURL(n), options: .atomic) }
    private static func cached(_ n: String) -> Data? {
        if let d = try? Data(contentsOf: cacheURL(n)) { return d }
        // first launch without internet: the copy that ships with the app
        if let u = Bundle.main.url(forResource: n, withExtension: "json") { return try? Data(contentsOf: u) }
        return nil
    }
    private static func age(_ n: String) -> Double {
        guard let a = try? FileManager.default.attributesOfItem(atPath: cacheURL(n).path), let m = a[.modificationDate] as? Date else { return .infinity }
        return Date().timeIntervalSince(m)
    }

    // MARK: helpers

    func trains(_ dir: String, _ wd: Int) -> [Train] { rail[dir]?[wd] ?? [] }
    func stopName(_ code: String?) -> String { code.flatMap { stops[$0]?.name } ?? (code ?? "") }
    func ll(_ code: String) -> (Double, Double)? { stops[code].map { ($0.lat, $0.lon) } }

    static func dist(_ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let R = 6371000.0, r = { (x: Double) in x * .pi / 180 }
        let dLa = r(b.0 - a.0), dLo = r(b.1 - a.1)
        let h = sin(dLa / 2) * sin(dLa / 2) + cos(r(a.0)) * cos(r(b.0)) * sin(dLo / 2) * sin(dLo / 2)
        return 2 * R * asin(sqrt(h))
    }
    static func walkMin(_ a: (Double, Double), _ b: (Double, Double)) -> Int { max(1, Int((dist(a, b) * 1.3 / 75).rounded())) }

    func lateness(_ line: String, _ at: Int) -> Lateness {
        let L = delays[line.filter(\.isNumber)]
        let h = at / 60
        let s = [h, h - 1, h + 1].compactMap { L?[String($0)] }.first { $0.count >= 4 && $0[0] >= 4 }
        guard let s else { return Lateness(usual: nil, safe: Self.lateDefault, known: false) }
        return Lateness(usual: max(0, Int(s[1].rounded())), safe: max(0, Int(s[2].rounded(.up))), known: true)
    }

    func tripsOf(_ r: Route, _ wd: Int, _ i: Int, _ j: Int) -> [Trip] {
        (r.days[String(wd)] ?? []).compactMap { x in
            guard x.count >= 2, x[1] < r.pats.count, i < r.pats[x[1]].count, j < r.pats[x[1]].count else { return nil }
            let p = r.pats[x[1]]
            return Trip(line: r.line, route: r.id, origin: x[0], at: x[0] + p[i], off: x[0] + p[j], from: r.stops[i], to: r.stops[j])
        }
    }

    /// Rosh HaAyin lines 71–74 towards the station ("to") or away from it ("from").
    func homeRoutes(_ dir: String, lines: [String]) -> [Route] {
        routes.filter { r in
            let toStation = r.to.contains("תחנת רכבת ראש העין צפון")
            let digits = r.line.filter(\.isNumber)
            return r.agency == "25" && ["71", "72", "73", "74"].contains(digits) && (dir == "to" ? toStation : !toStation)
                && (lines.isEmpty || lines.contains(digits))
        }
    }

    /// Stops your bus can pick you up at (for the stop picker), with the lines that stop there.
    func homeStops(lines: [String]) -> [(code: String, name: String, lines: [String])] {
        var seen: [String: Set<String>] = [:]
        for r in homeRoutes("to", lines: []) {
            for s in r.stops.dropLast() { seen[s, default: []].insert(r.line.filter(\.isNumber)) }
        }
        return seen.map { (code: $0.key, name: stopName($0.key), lines: $0.value.sorted()) }
            .filter { lines.isEmpty || !Set($0.lines).isDisjoint(with: lines) }
            .sorted { $0.name < $1.name }
    }

    // MARK: Herzliya: station <-> school (same for everyone at the school)

    struct Entrance { let key: String; let name: String; let ll: (Double, Double) }
    static let main = Entrance(key: "main", name: "Main entrance", ll: (32.16397, 34.82495))
    static let nw = Entrance(key: "nw", name: "New High School entrance", ll: (32.16410, 34.82615))
    struct HzStop { let key: String; let nick: String; let code: String; let ent: Entrance }
    static let hzStops = [HzStop(key: "chadash", nick: "החדש", code: "20633", ent: nw),
                          HzStop(key: "halicha", nick: "הליכה", code: "27103", ent: main)]
    static var hzWalk: Int { platform + walkMin(hzLL, main.ll) }

    struct HzBus { let trip: Trip; let kind: String; let nick: String; let walkA: Int; let walkB: Int }
    struct HzLeg { let kind: String; let nick: String; let arrive: Int; let walk: Int; let bus: HzBus? }

    private var hzCache: [Int: [HzBus]] = [:]
    func hzBuses(_ wd: Int) -> [HzBus] {
        if let c = hzCache[wd] { return c }
        var out: [HzBus] = []
        for P in Self.hzStops {
            guard let toLL = ll(P.code) else { continue }
            for r in routes {
                guard let j = r.stops.firstIndex(of: P.code), j > 0 else { continue }
                var best: (i: Int, d: Double)? = nil
                for i in 0..<j {
                    guard let l = ll(r.stops[i]) else { continue }
                    let d = Self.dist(l, Self.hzLL)
                    if d <= 320 && (best == nil || d < best!.d) { best = (i, d) }
                }
                guard let b = best, let fromLL = ll(r.stops[b.i]) else { continue }
                for t in tripsOf(r, wd, b.i, j) {
                    out.append(HzBus(trip: t, kind: P.key, nick: P.nick, walkA: Self.walkMin(Self.hzLL, fromLL) + Self.platform, walkB: Self.walkMin(toLL, P.ent.ll)))
                }
            }
        }
        out.sort { $0.trip.at < $1.trip.at }
        hzCache[wd] = out
        return out
    }

    /// Morning: the ways from a train arriving at Herzliya to school.
    func hzOptions(_ wd: Int, arr: Int) -> [HzLeg] {
        var out: [HzLeg] = []
        for P in Self.hzStops {
            if let b = hzBuses(wd).first(where: { $0.kind == P.key && $0.trip.at >= arr + $0.walkA && $0.trip.at <= arr + 30 }) {
                out.append(HzLeg(kind: P.key, nick: P.nick, arrive: b.trip.off + b.walkB, walk: b.walkB, bus: b))
            }
        }
        out.append(HzLeg(kind: "foot", nick: "", arrive: arr + Self.hzWalk, walk: Self.hzWalk, bus: nil))
        return out
    }
    func hzArrive(_ wd: Int, arr: Int, prefer: String) -> HzLeg {
        let opts = hzOptions(wd, arr: arr)
        if let c = opts.first(where: { $0.kind == prefer }) { return c }
        return opts.min { $0.arrive < $1.arrive }!
    }

    private var nearCache: [String: [(r: Route, i: Int, j: Int, from: String, to: String)]] = [:]
    /// Buses from near the school to near the station (for the trip home).
    private func schoolToStation(_ E: Entrance) -> [(r: Route, i: Int, j: Int, from: String, to: String)] {
        if let c = nearCache[E.key] { return c }
        var out: [(r: Route, i: Int, j: Int, from: String, to: String)] = []
        for r in routes {
            var best: (i: Int, j: Int, score: Double)? = nil
            for (i, a) in r.stops.enumerated() {
                guard let la = ll(a) else { continue }
                let da = Self.dist(la, E.ll)
                if da > 260 { continue }
                for j in (i + 1)..<max(i + 1, r.stops.count) {
                    guard let lb = ll(r.stops[j]) else { continue }
                    let db = Self.dist(lb, Self.hzLL)
                    if db > 320 { continue }
                    if best == nil || da + db < best!.score { best = (i, j, da + db) }
                }
            }
            if let b = best { out.append((r, b.i, b.j, r.stops[b.i], r.stops[b.j])) }
        }
        nearCache[E.key] = out
        return out
    }

    struct HzOut { let leave: Int; let walk: Int; let bus: Trip? }
    /// Afternoon: the latest you can leave school and still catch a train leaving at dep.
    func hzLeave(_ wd: Int, end: Int, dep: Int, walkOnly: Bool) -> HzOut? {
        let w = Self.hzWalk
        var best: HzOut? = dep - w >= end ? HzOut(leave: dep - w, walk: w, bus: nil) : nil
        if walkOnly { return best }
        for E in [Self.main, Self.nw] {
            for c in schoolToStation(E) {
                guard let fromLL = ll(c.from), let toLL = ll(c.to) else { continue }
                let wa = Self.walkMin(E.ll, fromLL), wb = Self.walkMin(toLL, Self.hzLL) + Self.platform
                for t in tripsOf(c.r, wd, c.i, c.j) where t.off + wb <= dep && t.at - wa >= end {
                    if best == nil || t.at - wa > best!.leave { best = HzOut(leave: t.at - wa, walk: wa, bus: t) }
                }
            }
        }
        return best
    }

    // MARK: live

    func fetchLive(_ codes: [String]) async {
        let list = Array(Set(codes.filter { !$0.isEmpty })).prefix(6)
        guard !list.isEmpty else { return }
        var c = URLComponents(url: Supa.site.appendingPathComponent("api/transit"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "stops", value: list.joined(separator: ","))]
        var r = URLRequest(url: c.url!)
        r.timeoutInterval = 12
        do {
            let (d, _) = try await URLSession.shared.data(for: r)
            guard let j = JSON.parse(d), j["ok"]?.bool != false, let s = j["stops"]?.object else { liveFailed = true; return }
            for (k, v) in s { liveStops[k] = (v.array ?? []).compactMap { $0.object } }
            liveAt = Date()
            liveFailed = false
        } catch { liveFailed = true }
    }

    private static let isoF: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    /// ISO time (with or without zone; Israel time if none) → minutes after today's midnight.
    static func isoMin(_ s: String?, dk: String) -> Int? {
        guard let s else { return nil }
        var d = isoF.date(from: s)
        if d == nil {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = IL.tz
            f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
            d = f.date(from: String(s.prefix(19)))
        }
        guard let d else { return nil }
        return IL.minutes(d) + IL.daysFrom(IL.dk(d), to: dk) * 1440
    }

    /// The live vehicle doing a planned trip: same line, same scheduled start.
    func liveBus(stop: String, trip: Trip, dk: String) -> Live? {
        guard let vs = liveStops[stop], liveAt.map({ Date().timeIntervalSince($0) < 5 * 60 }) == true else { return nil }
        guard let v = vs.first(where: { $0["line"]?.string == trip.line && Self.isoMin($0["dep"]?.string, dk: dk) == trip.origin }),
              let eta = Self.isoMin(v["eta"]?.string, dk: dk) else { return nil }
        return Live(eta: eta, tracked: v["live"]?.bool == true, delay: eta - trip.at)
    }
    func liveTrain(station: String, sched: Int, no: String, dk: String) -> Live? {
        guard !no.isEmpty, let vs = liveStops[station], liveAt.map({ Date().timeIntervalSince($0) < 5 * 60 }) == true,
              let v = vs.first(where: { $0["op"]?.string == "2" && $0["line"]?.string == no }),
              let eta = Self.isoMin(v["eta"]?.string, dk: dk) else { return nil }
        return Live(eta: eta, tracked: v["live"]?.bool == true, delay: eta - sched)
    }
}
