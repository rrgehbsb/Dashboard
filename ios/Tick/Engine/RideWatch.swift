import CoreLocation
import Foundation
import OSLog
import UIKit

/// Tells friends you're on the bus without you opening anything.
/// The iPhone wakes Tick when you leave your stop or reach a station or school (four small
/// circles, almost no battery). Then it looks at where you're moving: only when you really
/// follow your bus's route, past its stops, does it say "on bus 72". Never from the clock.
/// Friends get the words, never a position. Only on school days, only around your trip.
@MainActor
final class RideWatch: NSObject, CLLocationManagerDelegate {
    static let shared = RideWatch()

    struct Live: Equatable {
        var stage: String          // bus | rh | train | hz | school | left | home
        var line: String? = nil    // "72"
        var eta: Int? = nil        // minutes after midnight: at the next station
        var dir: String            // to | home
        var dk: String
        var at = Date()
        var json: JSON {
            var o: [String: JSON] = ["stage": .str(stage), "dir": .str(dir), "dk": .str(dk), "at": .num((at.timeIntervalSince1970 * 1000).rounded())]
            if let line { o["line"] = .str(line) }
            if let eta { o["eta"] = .num(Double(eta)) }
            return .obj(o)
        }
        init(stage: String, line: String? = nil, eta: Int? = nil, dir: String, dk: String) { self.stage = stage; self.line = line; self.eta = eta; self.dir = dir; self.dk = dk }
        init?(_ j: JSON?) {
            guard let j, let s = j["stage"]?.string, let d = j["dir"]?.string, let k = j["dk"]?.string, let a = j["at"]?.double else { return nil }
            stage = s; dir = d; dk = k; at = Date(timeIntervalSince1970: a / 1000); line = j["line"]?.string; eta = j["eta"]?.int
        }
    }

    static let key = "tickAutoRide"   // uid:settings
    private let log = Logger(subsystem: "io.github.rrgehbsb.tick", category: "ride")
    private(set) var live: Live? = nil
    private let lm = CLLocationManager()
    private weak var app: AppModel?
    private var tracking = false
    private var trackUntil = Date.distantPast
    private var chain: [String: [Int: Int]] = [:] // route id → stop → how many of its stops in a row brought you there
    private var fast = 0
    private var prev: (CLLocation, Date)? = nil
    private var bg: UIBackgroundTaskIdentifier = .invalid

    private static let rh = CLLocationCoordinate2D(latitude: 32.120865, longitude: 34.934527)
    private static let hz = CLLocationCoordinate2D(latitude: Transit.hzLL.0, longitude: Transit.hzLL.1)
    private static let school = CLLocationCoordinate2D(latitude: 32.16403, longitude: 34.82555)

    func begin(_ a: AppModel) {
        app = a
        lm.delegate = self
        if let d = Box.defaults.data(forKey: "tick.live"), let l = Live(JSON.parse(d)), l.dk == IL.today { live = l }
        refresh()
    }

    var allowed: Bool { lm.authorizationStatus == .authorizedAlways }
    var asked: Bool { lm.authorizationStatus != .notDetermined }

    /// Switched on in Friends: ask (the phone asks twice: "while using", then "always").
    func turnOn() {
        switch lm.authorizationStatus {
        case .notDetermined: lm.requestWhenInUseAuthorization()
        case .authorizedWhenInUse: lm.requestAlwaysAuthorization()
        default: break
        }
        refresh()
    }

    /// Put the four circles in place (or take them away). iOS keeps watching them when Tick is
    /// closed, and wakes it for a moment when you cross one.
    func refresh() {
        guard let app else { return }
        let on = app.autoRide && allowed && app.commute.stop != nil
        let want = on ? circles(app) : [:]
        if !on { stopTracking() }
        guard want != placed || watch == nil else { return }
        placed = want
        let before = setting
        setting = Task { [weak self] in
            await before?.value
            guard let self else { return }
            if self.watch == nil { self.watch = await CLMonitor("ride"); self.listen() }
            guard let m = self.watch else { return }
            for id in await m.identifiers where want[id] == nil { await m.remove(id) }
            for (id, c) in want {
                if let r = await m.record(for: id)?.condition as? CLMonitor.CircularGeographicCondition, c.same(r) { continue }
                await m.add(c.condition, identifier: id, assuming: .unsatisfied)
            }
            self.log.notice("watching \(want.count, privacy: .public) places")
        }
        #if targetEnvironment(simulator)
        if on { lm.distanceFilter = 20; lm.startUpdatingLocation() }
        #endif
    }
    #if targetEnvironment(simulator)
    /// The pretend iPhone can't watch places by itself, so it works them out from its pretend position.
    private func pretend(_ l: CLLocation) async {
        for (id, c) in placed {
            let inside = Transit.dist((l.coordinate.latitude, l.coordinate.longitude), (c.lat, c.lon)) < c.r, before = last[id]
            guard before != inside else { continue }
            last[id] = inside
            if before == nil && !inside { continue }
            await crossed(id, entered: inside)
        }
    }
    #endif
    private struct Circle: Equatable {
        let lat: Double, lon: Double, r: Double
        var condition: CLMonitor.CircularGeographicCondition { .init(center: CLLocationCoordinate2D(latitude: lat, longitude: lon), radius: r) }
        func same(_ o: CLMonitor.CircularGeographicCondition) -> Bool { abs(o.center.latitude - lat) < 1e-6 && abs(o.center.longitude - lon) < 1e-6 && o.radius == r }
    }
    private var placed: [String: Circle] = [:]
    private var watch: CLMonitor? = nil
    private var setting: Task<Void, Never>? = nil
    /// Where you were last seen (kept, because iOS may start Tick fresh just to tell it you moved).
    private var last: [String: Bool] = (UserDefaults.standard.dictionary(forKey: "tick.places") as? [String: Bool]) ?? [:] {
        didSet { UserDefaults.standard.set(last, forKey: "tick.places") }
    }

    private func circles(_ app: AppModel) -> [String: Circle] {
        var l = ["rh": Circle(lat: Self.rh.latitude, lon: Self.rh.longitude, r: 220), "hz": Circle(lat: Self.hz.latitude, lon: Self.hz.longitude, r: 220),
                 "school": Circle(lat: Self.school.latitude, lon: Self.school.longitude, r: 200)]
        if let s = app.commute.stop, let ll = app.transit.ll(s) { l["stop"] = Circle(lat: ll.0, lon: ll.1, r: 130) }
        return l
    }
    private func listen() {
        guard let m = watch else { return }
        Task { [weak self] in
            do {
                for try await e in await m.events {
                    guard let self else { return }
                    self.log.notice("\(e.identifier, privacy: .public) \(e.state == .satisfied ? "inside" : e.state == .unsatisfied ? "outside" : "unknown", privacy: .public)")
                    let why = [e.conditionUnsupported ? "unsupported" : nil, e.conditionLimitExceeded ? "too many" : nil, e.accuracyLimited ? "rough location only" : nil,
                               e.insufficientlyInUse ? "not in use" : nil, e.authorizationDenied ? "denied" : nil, e.persistenceUnavailable ? "can't save" : nil,
                               e.serviceSessionRequired ? "needs a session" : nil].compactMap { $0 }
                    if !why.isEmpty { self.log.error("\(e.identifier, privacy: .public) not watched: \(why.joined(separator: ", "), privacy: .public)") }
                    guard e.state == .satisfied || e.state == .unsatisfied, abs(e.date.timeIntervalSinceNow) < 300 else { continue }
                    let inside = e.state == .satisfied, before = self.last[e.identifier]
                    if before == inside { continue }
                    self.last[e.identifier] = inside
                    if before == nil && !inside { continue } // first look, not a move
                    await self.crossed(e.identifier, entered: inside)
                }
            } catch { self?.log.error("watching stopped: \(error.localizedDescription, privacy: .public)") }
            self?.watch = nil
        }
    }

    // MARK: what the phone tells us

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        Task { @MainActor in
            if m.authorizationStatus == .authorizedWhenInUse, self.app?.autoRide == true { m.requestAlwaysAuthorization() }
            self.refresh()
        }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) { Task { @MainActor in for x in l { await self.moved(x) } } }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError e: Error) {}
    /// Which trip this could belong to: the morning one or the way home (nil = not around a trip).
    private func trip() -> (TripPlan, String)? {
        guard let app else { return nil }
        let dk = IL.today, now = IL.nowMin
        if let m = app.morning(dk), now >= m.pick.leave - 45, now <= m.pick.arrive + 75 { return (m, "to") }
        if let a = app.afternoon(dk), now >= a.times.end - 60, now <= a.pick.arrive + 150 { return (a, "home") }
        return nil
    }

    private func crossed(_ id: String, entered: Bool) async {
        guard let app, app.autoRide else { return }
        log.notice("\(entered ? "reached" : "left", privacy: .public) \(id, privacy: .public)")
        hold()
        defer { release() }
        await app.ready()
        guard let (plan, dir) = trip() else { stopTracking(); return }
        let dk = plan.dk
        switch (dir, id, entered) {
        case ("to", "stop", _): track(45)                           // at the stop, or just left it: is it the bus?
        case ("to", "rh", true): stopTracking(); await say(Live(stage: "rh", dir: dir, dk: dk))
        case ("to", "rh", false): track(6)                          // left the station: is it the train?
        case ("to", "hz", true): stopTracking(); await say(Live(stage: "hz", dir: dir, dk: dk))
        case ("to", "school", true): stopTracking(); await say(Live(stage: "school", dir: dir, dk: dk))
        case ("home", "school", false): await say(Live(stage: "left", dir: dir, dk: dk))
        case ("home", "hz", true): await say(Live(stage: "hz", dir: dir, dk: dk))
        case ("home", "hz", false): track(6)
        case ("home", "rh", true): stopTracking(); await say(Live(stage: "rh", dir: dir, dk: dk))
        case ("home", "rh", false): track(40)
        case ("home", "stop", true): stopTracking(); await say(Live(stage: "home", dir: dir, dk: dk))
        default: break
        }
    }

    private func track(_ minutes: Double) {
        chain = [:]; fast = 0; prev = nil
        trackUntil = Date().addingTimeInterval(minutes * 60)
        guard !tracking else { return }
        tracking = true
        lm.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        lm.distanceFilter = 40
        lm.activityType = .otherNavigation
        lm.pausesLocationUpdatesAutomatically = false
        lm.allowsBackgroundLocationUpdates = true
        lm.startUpdatingLocation()
    }
    private func stopTracking() {
        guard tracking else { return }
        tracking = false
        #if !targetEnvironment(simulator)
        lm.stopUpdatingLocation()
        lm.allowsBackgroundLocationUpdates = false
        #endif
    }

    private func moved(_ l: CLLocation) async {
        #if targetEnvironment(simulator)
        await pretend(l)
        #endif
        guard tracking, let app else { return }
        guard Date() < trackUntil, let (plan, dir) = trip() else { stopTracking(); return }
        guard l.horizontalAccuracy >= 0, l.horizontalAccuracy < 120 else { return }
        #if !targetEnvironment(simulator)
        guard abs(l.timestamp.timeIntervalSinceNow) < 60 else { return }
        #endif
        let speed = l.speed >= 0 ? l.speed : prev.map { l.distance(from: $0.0) / max(1, Date().timeIntervalSince($0.1)) } ?? 0
        prev = (l, Date())
        if speed > 5 { fast += 1 }
        let here = (l.coordinate.latitude, l.coordinate.longitude)
        let atStation = Transit.dist(here, (Self.rh.latitude, Self.rh.longitude)) < 1200 || Transit.dist(here, (Self.hz.latitude, Self.hz.longitude)) < 1500
        let now = IL.nowMin

        // fast, and leaving a station when a train just left it: that's the train
        let fromStation = (dir == "to" && live?.stage == "rh") || (dir == "home" && live?.stage == "hz")
        if fromStation, fast >= 2, speed > 8, atStation || speed > 18 {
            let list = app.transit.trains(dir == "to" ? "toHerzliya" : "toRoshHaAyin", IL.weekday(plan.dk))
            if let t = list.last(where: { $0.dep <= now + 1 && now - $0.dep <= 12 }) {
                await say(Live(stage: "train", line: IL.hhmm(t.dep), eta: t.arr, dir: dir, dk: plan.dk))
                stopTracking()
            }
            return
        }
        // past the stops of a bus you could be on, one after the other: that's the bus
        guard fast >= 1 else { return }
        let wd = IL.weekday(plan.dk)
        var on: [(route: Transit.Route, stop: Int, n: Int)] = []
        for r in app.transit.homeRoutes(dir == "to" ? "to" : "from", lines: ["71", "72", "73", "74"]) {
            for (i, s) in r.stops.enumerated() {
                guard let ll = app.transit.ll(s), Transit.dist(here, ll) < 90 else { continue }
                let before = (max(0, i - 3)..<i).compactMap { chain[r.id]?[$0] }.max() ?? 0
                let n = max(chain[r.id]?[i] ?? 0, before + 1)
                chain[r.id, default: [:]][i] = n
                if n >= 3, i < r.stops.count - 1 { on.append((r, i, n)) }
            }
        }
        // the route you followed furthest (several lines share the first streets), and of those
        // the departure that's really due now at the stop you're passing
        guard let far = on.map(\.n).max() else { return }
        var pick: (line: String, off: Int, gap: Int)? = nil
        for (r, i, _) in on.filter({ $0.n == far }) {
            for t in app.transit.tripsOf(r, wd, i, r.stops.count - 1) {
                let gap = now - t.at                     // buses run late, hardly ever early
                guard gap >= -3, gap <= 20 else { continue }
                let score = abs(gap - 2) - (plan.pick.bus?.line == r.line ? 2 : 0)
                if pick == nil || score < pick!.gap { pick = (r.line, t.off + max(0, gap), score) }
            }
        }
        if live?.stage != "bus" { log.notice("followed \(far, privacy: .public) stops of \(on.map(\.route.line).joined(separator: "/"), privacy: .public)") }
        guard let pick else { return }
        // say it once, then only again if the time at the station moves by 3 minutes
        if let v = live, v.stage == "bus", v.line == pick.line, abs((v.eta ?? 0) - pick.off) < 3 { return }
        lm.desiredAccuracy = kCLLocationAccuracyHundredMeters; lm.distanceFilter = 150
        await say(Live(stage: "bus", line: pick.line, eta: dir == "to" ? pick.off : nil, dir: dir, dk: plan.dk))
    }

    /// You tapped "On the bus" yourself.
    func tapped(_ plan: TripPlan) {
        let b = plan.pick.bus
        Task { await say(Live(stage: plan.dir == "to" ? "bus" : "left", line: b?.line, eta: plan.dir == "to" ? b?.off : nil, dir: plan.dir, dk: plan.dk)) }
    }
    func untap() { live = nil; Box.defaults.removeObject(forKey: "tick.live"); if let app { Task { await app.friends.publish(app, force: true) } } }

    private func say(_ l: Live) async {
        guard let app else { return }
        log.notice("say \(l.stage, privacy: .public) \(l.line ?? "", privacy: .public) \(l.eta.map(IL.hhmm) ?? "", privacy: .public)")
        live = l
        Box.defaults.set(l.json.data, forKey: "tick.live")
        // the lock screen moves on by itself too
        if ["bus", "rh", "train", "hz", "left"].contains(l.stage) { app.doneBlocks.insert(l.dk + "|ride-" + (l.dir == "to" ? "to" : "home")) }
        app.refreshTrips()
        await app.friends.publish(app, force: true)
    }

    private func hold() { if bg == .invalid { bg = UIApplication.shared.beginBackgroundTask { [weak self] in self?.release() } } }
    private func release() { if bg != .invalid { UIApplication.shared.endBackgroundTask(bg); bg = .invalid } }
}

extension AppModel {
    /// "Tell friends when I'm on the bus" (by itself). Off until you switch it on.
    var autoRide: Bool { shareTrip && (settingsRow?.get(RideWatch.key)?.truthy ?? false) }
    func setAutoRide(_ on: Bool) {
        settingsRow?.set(RideWatch.key, .bool(on))
        if on { if !shareTrip { setShareTrip(true) }; RideWatch.shared.turnOn() } else { RideWatch.shared.refresh() }
    }
    /// Timetables from this phone (used when the iPhone wakes Tick in the background).
    func ready() async {
        await transit.load()
        await school.load(cls: schoolSettings.cls)
    }
}
