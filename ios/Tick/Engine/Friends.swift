import Foundation
import Observation

/// Friends, on the website's tables (supabase/friends-v3.sql + v4):
///   profiles (id, username, display_name) · friendships (requester, addressee, status)
///   presence (user_id, trip, trip_to) — your planned trips, only while "share my trains" is on
///   locations (user_id, lat, lng, loc_at, share_to) — only what friends chose to share
/// A friend's trip is shown as a PLAN. Where they really are only ever comes from a fresh
/// shared location: the clock can't know they missed a bus.
@MainActor @Observable
final class Friends {
    struct Person: Identifiable, Hashable {
        let id: String        // their user id
        let fid: Int          // the friendship row
        let username: String
        let name: String
        var initial: String { String((name.isEmpty ? username : name).prefix(1)).uppercased() }
        var display: String { name.isEmpty ? username : name }
    }
    /// One planned leg: [minute, kind, detail] as the website sends it.
    struct Seg: Hashable { let at: Int; let kind: String; let detail: String }
    struct Loc { let lat: Double; let lng: Double; let at: Date }

    private(set) var loaded = false
    private(set) var failed = false
    private(set) var me: (username: String, name: String)? = nil
    private(set) var people: [Person] = []
    private(set) var incoming: [Person] = []
    private(set) var outgoing: [Person] = []
    private(set) var trips: [String: JSON] = [:]
    private(set) var locs: [String: Loc] = [:]
    private(set) var demoMode = false

    @ObservationIgnored private weak var supa: Supa?
    @ObservationIgnored private var loading = false
    @ObservationIgnored private var lastLoad = Date.distantPast
    @ObservationIgnored private var lastSent: (key: String, at: Date)? = nil

    func attach(_ s: Supa) { supa = s }
    /// Demo of a brand-new account: no friends, nothing to load.
    func markEmptyDemo() { reset(); demoMode = true; loaded = true }
    func reset() {
        loaded = false; failed = false; me = nil; people = []; incoming = []; outgoing = []; trips = [:]; locs = [:]; demoMode = false
        lastSent = nil
    }

    // MARK: loading

    private func get(_ path: String, _ q: [(String, String)]) async throws -> [JSON] {
        guard let supa else { throw Supa.Failure(message: "Signed out") }
        let (d, code) = try await supa.rest(path, query: q.map { URLQueryItem(name: $0.0, value: $0.1) })
        guard code == 200 else { throw Supa.Failure(message: "Couldn’t load friends (\(code))") }
        return JSON.parse(d)?.array ?? []
    }
    private func send(_ path: String, _ q: [(String, String)] = [], method: String, body: JSON? = nil, prefer: String? = nil) async throws {
        guard let supa else { throw Supa.Failure(message: "Signed out") }
        let (d, code) = try await supa.rest(path, query: q.map { URLQueryItem(name: $0.0, value: $0.1) }, method: method, body: body?.data, prefer: prefer)
        if code >= 300 {
            let msg = String(data: d, encoding: .utf8) ?? ""
            if msg.contains("duplicate") || msg.contains("23505") { throw Supa.Failure(message: "That one’s taken.", code: "taken") }
            throw Supa.Failure(message: "Couldn’t save (\(code))")
        }
    }

    func load(_ app: AppModel, force: Bool = false) async {
        guard !demoMode, let supa, let uid = supa.uid, !loading else { return }
        if !force && Date().timeIntervalSince(lastLoad) < 15 { return }
        loading = true
        defer { loading = false; lastLoad = Date() }
        do {
            let mine = try await get("profiles", [("id", "eq.\(uid)"), ("select", "id,username,display_name")])
            me = mine.first.map { ($0["username"]?.string ?? "", $0["display_name"]?.string ?? "") }
            let fr = try await get("friendships", [("select", "id,requester,addressee,status")])
            let other = { (f: JSON) in f["requester"]?.string == uid ? f["addressee"]?.string ?? "" : f["requester"]?.string ?? "" }
            let ids = Array(Set(fr.map(other))).filter { !$0.isEmpty }
            var profs: [String: JSON] = [:]
            if !ids.isEmpty {
                for p in try await get("profiles", [("id", "in.(\(ids.joined(separator: ",")))"), ("select", "id,username,display_name")]) {
                    if let id = p["id"]?.string { profs[id] = p }
                }
            }
            func person(_ f: JSON) -> Person {
                let o = other(f), p = profs[o]
                return Person(id: o, fid: f["id"]?.int ?? 0, username: p?["username"]?.string ?? "someone", name: p?["display_name"]?.string ?? "")
            }
            let acc = fr.filter { $0["status"]?.string == "accepted" }.map(person).sorted { $0.display.lowercased() < $1.display.lowercased() }
            incoming = fr.filter { $0["status"]?.string != "accepted" && $0["addressee"]?.string == uid }.map(person)
            outgoing = fr.filter { $0["status"]?.string != "accepted" && $0["requester"]?.string == uid }.map(person)
            people = acc
            if !acc.isEmpty {
                let list = "in.(\(acc.map(\.id).joined(separator: ",")))"
                var t: [String: JSON] = [:]
                for p in (try? await get("presence", [("user_id", list), ("select", "user_id,trip,updated_at")])) ?? [] {
                    if let id = p["user_id"]?.string, let trip = p["trip"], !trip.isNull { t[id] = trip }
                }
                trips = t
                var l: [String: Loc] = [:]
                let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                let iso2 = ISO8601DateFormatter()
                for r in (try? await get("locations", [("user_id", list), ("select", "user_id,lat,lng,loc_at")])) ?? [] {
                    guard let id = r["user_id"]?.string, let la = r["lat"]?.double, let ln = r["lng"]?.double, let s = r["loc_at"]?.string,
                          let d = iso.date(from: s) ?? iso2.date(from: s) else { continue }
                    l[id] = Loc(lat: la, lng: ln, at: d)
                }
                locs = l
            } else { trips = [:]; locs = [:] }
            failed = false
            loaded = true
            await publish(app)
        } catch {
            failed = true
            loaded = true
        }
    }

    // MARK: profile and requests

    static func clean(_ u: String) -> String {
        u.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "@", with: "")
    }
    static func validUsername(_ u: String) -> Bool { u.range(of: #"^[a-z0-9_.]{3,20}$"#, options: .regularExpression) != nil }

    func setUsername(_ raw: String, name: String) async throws {
        let u = Self.clean(raw)
        guard Self.validUsername(u) else { throw Supa.Failure(message: "3 to 20 letters, numbers, _ or . (no spaces).") }
        guard let uid = supa?.uid else { return }
        let hits = try await get("profiles", [("username", "ilike.\(u)"), ("select", "id")])
        if hits.contains(where: { $0["id"]?.string != uid }) { throw Supa.Failure(message: "@\(u) is taken. Try another.") }
        try await send("profiles", [("on_conflict", "id")], method: "POST",
                       body: .arr([.obj(["id": .str(uid), "username": .str(u), "display_name": .str(name)])]), prefer: "resolution=merge-duplicates,return=minimal")
        me = (u, name)
    }

    /// Send a request by username (or accept theirs, if they already asked you).
    func add(_ raw: String, app: AppModel) async throws -> String {
        let u = Self.clean(raw)
        guard let uid = supa?.uid, !u.isEmpty else { return "" }
        if u == me?.username { throw Supa.Failure(message: "That’s you.") }
        let hits = try await get("profiles", [("username", "ilike.\(u)"), ("select", "id,username,display_name")])
        guard let p = hits.first, let pid = p["id"]?.string else { throw Supa.Failure(message: "No one is called @\(u). Check the spelling with your friend.") }
        if people.contains(where: { $0.id == pid }) { return "You’re already friends." }
        if let inc = incoming.first(where: { $0.id == pid }) { try await accept(inc, app: app); return "You’re friends now." }
        if outgoing.contains(where: { $0.id == pid }) { return "Already asked. It shows up once they say yes." }
        try await send("friendships", method: "POST", body: .obj(["requester": .str(uid), "addressee": .str(pid), "status": "pending"]), prefer: "return=minimal")
        await load(app, force: true)
        return "Asked @\(u). They’ll see it in Friends."
    }

    func accept(_ p: Person, app: AppModel) async throws {
        try await send("friendships", [("id", "eq.\(p.fid)")], method: "PATCH", body: .obj(["status": "accepted"]), prefer: "return=minimal")
        await load(app, force: true)
    }

    func remove(_ p: Person, app: AppModel) async throws {
        try await send("friendships", [("id", "eq.\(p.fid)")], method: "DELETE")
        await load(app, force: true)
    }

    // MARK: sharing your trains (presence.trip, the website's v3 format)

    func publish(_ app: AppModel, force: Bool = false) async {
        guard !demoMode, let uid = supa?.uid, app.shareTrip else { return }
        guard var t = Self.weekPlan(app) else { return }
        // where you are on today's trip, in words (only from the ride detector or your own tap)
        if let l = RideWatch.shared.live, l.dk == IL.today { t.set("live", l.json) }
        let key = String(data: t.data, encoding: .utf8) ?? ""
        if !force, let l = lastSent, l.key == key, Date().timeIntervalSince(l.at) < 30 * 60 { return }
        do {
            try await send("presence", [("on_conflict", "user_id")], method: "POST",
                           body: .arr([.obj(["user_id": .str(uid), "trip": t, "updated_at": .str(ISO8601DateFormatter().string(from: Date()))])]),
                           prefer: "resolution=merge-duplicates,return=minimal")
            lastSent = (key, Date())
        } catch {}
    }

    func unpublish() async {
        guard !demoMode, let uid = supa?.uid else { return }
        try? await send("presence", [("on_conflict", "user_id")], method: "POST",
                        body: .arr([.obj(["user_id": .str(uid), "trip": .null, "updated_at": .str(ISO8601DateFormatter().string(from: Date()))])]),
                        prefer: "resolution=merge-duplicates,return=minimal")
        lastSent = nil
    }

    static func legTo(_ w: Way) -> [JSON] {
        var s: [(Int, String, String)] = [(w.leave, "walk", w.bus != nil ? "stop" : "rh")]
        if let b = w.bus { s += [(b.at, "bus", b.line), (b.off, "station", "rh")] }
        s.append((w.train.dep, "train", w.train.no))
        if let h = w.hzBus { s += [(w.train.arr, "walk", "hzstop"), (h.at, "bus", h.line + (w.hzNick.isEmpty ? "" : " · " + w.hzNick)), (h.off, "walk", "school")] }
        else { s.append((w.train.arr, "walk", "school")) }
        s.append((w.arrive, "school", ""))
        return s.map { .arr([.num(Double($0.0)), .str($0.1), .str($0.2)]) }
    }
    static func legHome(_ w: Way) -> [JSON] {
        var s: [(Int, String, String)] = [(w.leave, "walk", w.hzBus != nil ? "hzstop" : "hz")]
        if let h = w.hzBus { s += [(h.at, "bus", h.line), (h.off, "station", "hz")] }
        else { s.append((min(w.train.dep, w.leave + Transit.hzWalk), "station", "hz")) }
        s += [(w.train.dep, "train", w.train.no), (w.train.arr, "station", "rh")]
        if let b = w.bus { s.append((b.at, "bus", b.line)) }
        s.append((w.arrive, "home", ""))
        return s.map { .arr([.num(Double($0.0)), .str($0.1), .str($0.2)]) }
    }

    /// The coming week, there and back, so friends see your plan even if you don't open the app.
    static func weekPlan(_ app: AppModel) -> JSON? {
        var days: [String: JSON] = [:]
        for off in 0..<7 {
            let dk = IL.add(IL.today, off)
            var day: [String: JSON] = [:]
            if let m = app.morning(dk) {
                day["to"] = .arr(legTo(m.pick))
                if app.rideOk(dk) == m.pick.train.dep { day["ok"] = 1 }
            }
            if let a = app.afternoon(dk) {
                day["home"] = .arr(legHome(a.pick))
                if app.rideOk(dk, home: true) == a.pick.train.dep { day["okHome"] = 1 }
            }
            if !day.isEmpty { days[dk] = .obj(day) }
        }
        return days.isEmpty ? nil : .obj(["v": 3, "days": .obj(days)])
    }

    // MARK: reading a friend's plan

    func leg(_ p: Person, _ dk: String, _ dir: String) -> [Seg]? {
        guard let t = trips[p.id], t["v"]?.int == 3, let raw = t["days"]?[dk]?[dir]?.array, !raw.isEmpty else { return nil }
        let segs = raw.compactMap { x -> Seg? in
            guard let a = x.array, a.count >= 2, let m = a[0].int, let k = a[1].string else { return nil }
            return Seg(at: m, kind: k, detail: a.count > 2 ? a[2].string ?? "" : "")
        }
        return segs.isEmpty ? nil : segs
    }
    func confirmed(_ p: Person, _ dk: String, _ dir: String) -> Bool {
        trips[p.id]?["days"]?[dk]?[dir == "to" ? "ok" : "okHome"]?.truthy ?? false
    }
    static func train(_ s: [Seg]) -> Int? { s.first { $0.kind == "train" }?.at }

    /// "Bus 74 at 07:12, train 07:49."
    static func planText(_ s: [Seg], dir: String) -> String {
        let tr = train(s).map { "train \(IL.hhmm($0))" }
        if dir == "to" {
            let b = s.first { $0.kind == "bus" }.map { "Bus \($0.detail.split(separator: " ").first ?? "") at \(IL.hhmm($0.at))" }
            return [b, tr.map { b == nil ? Moments.cap($0) : $0 }].compactMap { $0 }.joined(separator: ", ") + "."
        }
        return "Out at \(IL.hhmm(s[0].at))" + (tr.map { ", \($0)" } ?? "") + "."
    }

    struct Status { let text: String; let note: String; let live: Bool }

    /// What a friend is really doing now, else their plan (and it says it's a plan).
    func status(_ p: Person, dk: String, dir: String) -> Status {
        let now = IL.nowMin
        if let l = RideWatch.Live(trips[p.id]?["live"]), l.dk == IL.today {
            let ago = max(0, Int(IL.now.timeIntervalSince(l.at) / 60))
            let when = ago < 1 ? "just now" : "\(ago) min ago"
            switch l.stage {
            case "bus" where ago <= 50:
                let eta = l.eta.map { $0 > now ? "At the station \(IL.hhmm($0))." : "Should be at the station." }
                return Status(text: "On bus \(l.line ?? "")", note: eta ?? "Since \(when).", live: true)
            case "train" where ago <= 40:
                return Status(text: "On the \(l.line ?? "") train", note: l.eta.map { $0 > now ? "Gets off \(IL.hhmm($0))." : "Just got off." } ?? "", live: true)
            case "rh" where ago <= 25: return Status(text: "At Rosh HaAyin North", note: "Got there \(when).", live: true)
            case "hz" where ago <= 25: return Status(text: "At Herzliya station", note: "Got there \(when).", live: true)
            case "school" where ago <= 120: return Status(text: "At school", note: "Got there \(when).", live: true)
            case "left" where ago <= 25: return Status(text: "Left school", note: "\(Moments.cap(when)).", live: true)
            case "home" where ago <= 60: return Status(text: "Home", note: "\(Moments.cap(when)).", live: true)
            default: break
            }
        }
        if let l = live(p), let place = l.place { return Status(text: place, note: l.ago < 1 ? "Just now." : "\(l.ago) min ago.", live: true) }
        guard let g = leg(p, dk, dir) else { return Status(text: "No plan shared", note: "", live: false) }
        return Status(text: Self.planText(g, dir: dir), note: "Their plan \(dk == IL.today ? "for today" : "for \(IL.whenMid(dk))").", live: false)
    }

    /// A fresh shared location (20 min or less), and where that is.
    func live(_ p: Person) -> (ago: Int, place: String?, stage: Int?)? {
        guard let l = locs[p.id] else { return nil }
        let age = max(0, Int(Date().timeIntervalSince(l.at) / 60))
        guard age <= 20 else { return nil }
        let ll = (l.lat, l.lng)
        let rh = (32.120865, 34.934527)  // Rosh HaAyin North station (as v3/commute.js)
        if Transit.dist(ll, rh) < 350 { return (age, "At Rosh HaAyin North station", 3) }
        if Transit.dist(ll, Transit.hzLL) < 350 { return (age, "At Herzliya station", 5) }
        if Transit.dist(ll, Transit.main.ll) < 220 { return (age, "At school", 7) }
        return (age, nil, nil)
    }

    // MARK: demo

    func startDemo() {
        demoMode = true
        loaded = true
        me = ("tom", "Tom")
        people = [Person(id: "n", fid: 1, username: "noa.k", name: "Noa"), Person(id: "d", fid: 2, username: "dan_l", name: "Dan"),
                  Person(id: "m", fid: 3, username: "maya", name: "Maya")]
    }

    /// Demo friends ride the trains around yours.
    func demoTrips(_ app: AppModel) {
        guard demoMode, trips.isEmpty else { return }
        var t: [String: JSON] = [:]
        for (i, p) in people.enumerated() {
            var days: [String: JSON] = [:]
            for off in 0..<3 {
                let dk = IL.add(IL.today, off)
                var day: [String: JSON] = [:]
                if let m = app.morning(dk) {
                    let w = m.ways[max(0, min(m.ways.count - 1, m.chosen + (i == 1 ? -1 : 1)))]
                    day["to"] = .arr(Self.legTo(w)); if i != 1 { day["ok"] = 1 }
                }
                if let a = app.afternoon(dk) {
                    let w = a.ways[min(a.ways.count - 1, i == 2 ? 1 : 0)]
                    day["home"] = .arr(Self.legHome(w)); if i == 0 { day["okHome"] = 1 }
                }
                if !day.isEmpty { days[dk] = .obj(day) }
            }
            guard !days.isEmpty else { return } // timetables not loaded yet: try again later
            var o: [String: JSON] = ["v": 3, "days": .obj(days)]
            // for the sample: Noa is on the bus, Dan is already at the station
            if let m = app.morning(IL.today), IL.nowMin < m.pick.arrive, IL.nowMin > m.pick.leave - 40 {
                var l = RideWatch.Live(stage: i == 0 ? "bus" : "rh", line: i == 0 ? "72" : nil, eta: i == 0 ? IL.nowMin + 17 : nil, dir: "to", dk: IL.today)
                l.at = IL.now.addingTimeInterval(-60)
                if i < 2 { o["live"] = l.json }
            }
            t[p.id] = .obj(o)
        }
        trips = t
    }
}

extension AppModel {
    /// Your trains go to your friends only while this is on (off until you switch it on).
    var shareTrip: Bool { settingsRow?.get("shareTrip")?.truthy ?? false }
    func setShareTrip(_ on: Bool) {
        settingsRow?.set("shareTrip", .bool(on))
        Task { if on { await friends.publish(self) } else { await friends.unpublish() } }
    }

    /// "I'm on it": the train you confirmed for a day (rideOk = the website's key; rideOkHome for the way back).
    func rideOk(_ dk: String, home: Bool = false) -> Int? { settingsRow?.get(home ? "rideOkHome" : "rideOk")?[dk]?.int }
    func setRideOk(_ dk: String, home: Bool = false, train: Int?) {
        let key = home ? "rideOkHome" : "rideOk"
        var r = settingsRow?.get(key)?.object ?? [:]
        for k in r.keys where k < IL.today { r[k] = nil }
        r[dk] = train.map { .num(Double($0)) }
        settingsRow?.set(key, .obj(r))
        Task { await friends.publish(self) }
    }
}
