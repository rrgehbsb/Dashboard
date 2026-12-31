import SwiftUI
import UserNotifications

/// Tank's state: your workouts, the set you're about to do, and what you ate today.
@MainActor @Observable
final class TankModel: Base {
    static let shared = TankModel()
    var youOpen = false
    var eatOpen = false
    /// Food you add goes to this day (nil = today).
    var eatDay: String?
    /// The gauge already filled up for this day.
    @ObservationIgnored var shown = ""
    /// A widget asked for the gym page.
    var wantGym = false
    /// Things you ate that Claude is still working out, and what went wrong with the last one.
    var cooking: [Cooking] = []
    var foodNote: String? { didSet { if foodNote != nil, foodNote != oldValue { fade() } } }
    @ObservationIgnored private var fading: Task<Void, Never>?
    private func fade() {
        fading?.cancel()
        // it waits until the Undo bar in front of it is gone, and then stays long enough to read
        fading = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 11_000_000_000)
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.25)) { self?.foodNote = nil } }
        }
    }

    /// Where you are in the workout. Kept on this phone, so a button on the lock screen knows it too.
    struct Spot: Codable, Equatable {
        var dk = ""                        // the day it's about
        var workout: String?               // picked yourself
        var lift: String?                  // picked yourself
        var turned: [String: Double] = [:] // weights you turned the ruler to
        var last: [String] = []            // the set you just did: lift, number
        var rest: Rest?
        var stopped = ""                   // the day you said "that's it"
    }
    var spot = Spot() { didSet { if spot != oldValue { keep(); watch() } } }
    @ObservationIgnored var lastPress = Date.distantPast
    @ObservationIgnored var pastCache: (rev: Int, all: [String: [Past]])?
    @ObservationIgnored private var bell: Task<Void, Never>?

    var gym: CloudRow? { row("po-coach") }
    var food: CloudRow? { row("food") }
    override var areas: [String] { ["po-coach", "food", "settings"] }

    override func started() {
        if demo { TankSample.fill(self) }
        gym?.merge[GymKey.logs] = Gym.mergeLogs
        food?.merge["days"] = Meals.mergeDays
        if !demo, let d = UserDefaults.standard.data(forKey: "tank.spot"), let s = try? JSONDecoder().decode(Spot.self, from: d) { spot = s }
        newDay()
    }
    override func stopped() {
        spot = Spot(); cooking = []; foodNote = nil
        UserDefaults.standard.removeObject(forKey: "tank.spot")
        TankLive.end(); TankSnap.clear()
    }
    override func pulled() async {
        guard signedIn || demo else { return }
        newDay()
        TankLive.plan(self)
        TankSnap.soon(self)
    }

    /// Yesterday's picks don't count today.
    func newDay() {
        let d = gymDay
        if spot.dk != d { spot = Spot(dk: d) }
        if let r = spot.rest, r.until <= Date() { spot.rest = nil }
        watch()
    }
    func gymChanged() { TankLive.show(self); TankSnap.soon(self) }

    private func keep() {
        guard !demo, let d = try? JSONEncoder().encode(spot) else { return }
        UserDefaults.standard.set(d, forKey: "tank.spot")
    }
    /// The rest runs out: the page turns to the next set, with a buzz in your hand.
    private func watch() {
        bell?.cancel()
        guard let r = spot.rest else { TankLive.quiet(); return }
        TankLive.ring(self, r)
        bell = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, r.until.timeIntervalSinceNow) * 1e9))
            guard !Task.isCancelled, let self, self.spot.rest == r else { return }
            Buzz.done()
            self.rested()
        }
    }

    // MARK: settings

    /// How long you rest when a lift hasn't got its own time yet.
    var restSeconds: Int { row("settings")?.get("tankRest")?.int ?? 120 }
    func setRestSeconds(_ s: Int) { row("settings")?.set("tankRest", .num(Double(s))) }
    /// The first set on the lock screen when your routine in Tick says it's gym time.
    var offers: Bool { row("settings")?.get("tankOffer")?.bool ?? true }
    func setOffers(_ v: Bool) { row("settings")?.set("tankOffer", .bool(v)); TankLive.plan(self) }
    /// You only want the food, so the gym page stays away (or the other way round).
    var shows: (gym: Bool, food: Bool) {
        let s = row("settings")?.get("tankShows")?.string
        return (s != "food", s != "gym")
    }
    func setShows(gym: Bool, food: Bool) { row("settings")?.set("tankShows", .str(gym == food ? "both" : gym ? "gym" : "food")) }

    /// A photo costs a little of the money set aside for Claude, so it asks once before the first one.
    var photos: Bool { row("settings")?.get("tankPhotos")?.bool ?? false }
    func setPhotos(_ v: Bool) { row("settings")?.set("tankPhotos", .bool(v)) }

    /// Gym in your routine (set in Tick): when it starts on a day.
    func gymTime(_ dk: String) -> (start: Int, end: Int)? {
        for r in row("settings")?.get("tickRoutine")?.array ?? [] {
            let n = (r["name"]?.string ?? "").lowercased()
            guard n.contains("gym") || n.contains("כושר") || n.contains("workout"), r["on"]?.truthy ?? true, let s = IL.tm(r["start"]?.string), let e = IL.tm(r["end"]?.string),
                  (r["days"]?.array ?? []).contains(where: { $0.int == IL.weekday(dk) }) else { continue }
            return (s, max(e, s + 15))
        }
        return nil
    }
    /// Right now you're probably at the gym.
    var atGym: Bool {
        if spot.rest != nil { return true }
        if let f = finish, f.minutes > 0, next != nil { return true }
        guard let g = gymTime(IL.today) else { return false }
        return IL.nowMin >= g.start - 30 && IL.nowMin <= g.end
    }
}
