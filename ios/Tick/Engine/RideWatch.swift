import CoreLocation
import Foundation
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
    private(set) var live: Live? = nil
    private let lm = CLLocationManager()
    private weak var app: AppModel?
    private var tracking = false
    private var trackUntil = Date.distantPast
    private var passed: [String: [Int]] = [:]   // route id → which of its stops you went past
    private var fast = 0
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

    /// Put the four circles in place (or take them away).
    func refresh() {
        guard let app else { return }
        let on = app.autoRide && allowed && app.commute.stop != nil
        let want = on ? circles(app) : []
        for r in lm.monitoredRegions where !want.contains(where: { $0.identifier == r.identifier && same($0, r) }) { lm.stopMonitoring(for: r) }
        for r in want where !lm.monitoredRegions.contains(where: { $0.identifier == r.identifier && same($0, r) }) { lm.startMonitoring(for: r) }
        if !on { stopTracking() }
    }
    private func same(_ a: CLRegion, _ b: CLRegion) -> Bool {
        guard let a = a as? CLCircularRegion, let b = b as? CLCircularRegion else { return false }
        return abs(a.center.latitude - b.center.latitude) < 0.0002 && abs(a.center.longitude - b.center.longitude) < 0.0002
    }
    private func circles(_ app: AppModel) -> [CLCircularRegion] {
        var l = [CLCircularRegion(center: Self.rh, radius: 220, identifier: "rh"), CLCircularRegion(center: Self.hz, radius: 220, identifier: "hz"),
                 CLCircularRegion(center: Self.school, radius: 200, identifier: "school")]
        if let s = app.commute.stop, let ll = app.transit.ll(s) {
            l.append(CLCircularRegion(center: CLLocationCoordinate2D(latitude: ll.0, longitude: ll.1), radius: 130, identifier: "stop"))
        }
        l.forEach { $0.notifyOnEntry = true; $0.notifyOnExit = true }
        return l
    }

    // MARK: what the phone tells us

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        Task { @MainActor in
            if m.authorizationStatus == .authorizedWhenInUse, self.app?.autoRide == true { m.requestAlwaysAuthorization() }
            self.refresh()
        }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didEnterRegion r: CLRegion) { Task { @MainActor in await self.crossed(r.identifier, entered: true) } }
    nonisolated func locationManager(_ m: CLLocationManager, didExitRegion r: CLRegion) { Task { @MainActor in await self.crossed(r.identifier, entered: false) } }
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
        hold()
        defer { release() }
        await app.ready()
        guard let (plan, dir) = trip() else { stopTracking(); return }
        let dk = plan.dk
        switch (dir, id, entered) {
        case ("to", "stop", false): track(35)                       // left the stop: is it the bus?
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
        passed = [:]; fast = 0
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
        lm.stopUpdatingLocation()
        lm.allowsBackgroundLocationUpdates = false
    }

    private func moved(_ l: CLLocation) async {
        guard tracking, let app else { return }
        guard Date() < trackUntil, let (plan, dir) = trip() else { stopTracking(); return }
        guard l.horizontalAccuracy >= 0, l.horizontalAccuracy < 120, abs(l.timestamp.timeIntervalSinceNow) < 60 else { return }
        if l.speed > 5 { fast += 1 }
        let here = (l.coordinate.latitude, l.coordinate.longitude)
        let atStation = Transit.dist(here, (Self.rh.latitude, Self.rh.longitude)) < 1200 || Transit.dist(here, (Self.hz.latitude, Self.hz.longitude)) < 1500
        let now = IL.nowMin

        // fast, and leaving a station when a train just left it: that's the train
        let fromStation = (dir == "to" && live?.stage == "rh") || (dir == "home" && live?.stage == "hz")
        if fromStation, fast >= 2, l.speed > 8, atStation || l.speed > 18 {
            let list = app.transit.trains(dir == "to" ? "toHerzliya" : "toRoshHaAyin", IL.weekday(plan.dk))
            if let t = list.last(where: { $0.dep <= now + 1 && now - $0.dep <= 12 }) {
                await say(Live(stage: "train", line: IL.hhmm(t.dep), eta: t.arr, dir: dir, dk: plan.dk))
                stopTracking()
            }
            return
        }
        // past the stops of a bus you could be on: that's the bus
        guard fast >= 1 else { return }
        for r in app.transit.homeRoutes(dir == "to" ? "to" : "from", lines: ["71", "72", "73", "74"]) {
            for (i, s) in r.stops.enumerated() {
                guard let ll = app.transit.ll(s), Transit.dist(here, ll) < 90 else { continue }
                if passed[r.id]?.last != i, i > (passed[r.id]?.last ?? -1) { passed[r.id, default: []].append(i) }
            }
        }
        // the route whose stops you followed furthest; several lines can share the first streets
        let best = passed.filter { $0.value.count >= 3 }.max { a, b in a.value.count < b.value.count }
        guard let best else { return }
        let tied = passed.filter { $0.value.count == best.value.count }.keys
        let routes = app.transit.homeRoutes(dir == "to" ? "to" : "from", lines: ["71", "72", "73", "74"]).filter { tied.contains($0.id) }
        // among those: the departure that's really due now at the stop you're passing
        var pick: (line: String, off: Int, gap: Int)? = nil
        for r in routes {
            guard let i = passed[r.id]?.last, i < r.stops.count - 1 else { continue }
            for t in app.transit.tripsOf(r, IL.weekday(plan.dk), i, r.stops.count - 1) {
                let gap = now - t.at                     // buses run late, hardly ever early
                guard gap >= -3, gap <= 20 else { continue }
                let score = abs(gap - 2) - (plan.pick.bus?.line == r.line ? 2 : 0)
                if pick == nil || score < pick!.gap { pick = (r.line, t.off + max(0, gap), score) }
            }
        }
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
