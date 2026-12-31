import ActivityKit
import AppIntents
import Foundation

/// The lock-screen / Dynamic Island countdown for a trip. It ticks by itself
/// (Text(timerInterval:)), so the app doesn't need to run in the background.
struct TripAttributes: ActivityAttributes {
    struct Step: Codable, Hashable {
        var at: Date
        var name: String // "Bus 72"
        var icon: String // SF Symbol
    }
    public struct ContentState: Codable, Hashable {
        /// "leave" = counting down to leaving, "riding" = on the way
        var stage: String
        /// What the number counts to
        var target: Date
        /// When the ruler starts (its left end)
        var from: Date
        /// "Leave in", "Train in", "School in"
        var lead: String
        /// What's still ahead, in order
        var steps: [Step]
        var arrive: Date
        var place: String // "school" / "home"
        var shift: Double = 0 // only when testing with a pretend time
    }
    var trip: String // "to" or "home"
    var day: String  // "2027-01-04"
}

/// The button on the lock screen: switches the countdown to the next step of the trip.
struct OnMyWayIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "On my way"
    static let description = IntentDescription("Switch the countdown to the next step of your trip.")
    static let isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        for a in Activity<TripAttributes>.activities where a.activityState == .active || a.activityState == .stale {
            guard a.content.state.stage == "leave" else { continue }
            let s = a.content.state.aboard.moved(to: Date())
            await a.update(ActivityContent(state: s, staleDate: s.target))
        }
        await FromWidget.riding?() // friends see it too
        return .result()
    }
}

extension TripAttributes.ContentState {
    /// What it shows once its time has passed.
    var passed: Self {
        guard target >= arrive.addingTimeInterval(-1) else { return onItsOwn }
        var s = self
        s.stage = "there"; s.steps = []
        s.lead = place == "school" ? "At school" : "Home"
        return s
    }
    /// Nobody touched it (no app is running then): count to the end of the trip, which stays
    /// right all the way.
    private var onItsOwn: Self {
        var s = self
        s.stage = "riding"
        s.steps = steps.filter { $0.at >= target }
        s.from = target; s.target = arrive
        s.lead = "\(place.prefix(1).uppercased() + place.dropFirst()) in"
        return s
    }
    /// "On the bus": that bus isn't something to wait for any more.
    var aboard: Self {
        var s = self
        if place == "school", let f = s.steps.first, f.icon == "bus.fill", s.steps.count > 1, f.at.timeIntervalSinceNow > -60 { s.steps.removeFirst() }
        return s
    }
    /// The next step from this moment on.
    func moved(to now: Date) -> Self {
        var s = self
        s.stage = "riding"
        s.steps = steps.filter { $0.at > now }
        guard let n = s.steps.first else { s.lead = "\(place.prefix(1).uppercased() + place.dropFirst()) in"; s.target = arrive; return s }
        s.from = now
        s.target = n.at
        s.lead = "\(n.name) in"
        return s
    }
}
