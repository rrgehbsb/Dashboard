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
    }
    var trip: String // "to" or "home"
}

/// The button on the lock screen: switches the countdown to the next step of the trip.
struct OnMyWayIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "On my way"
    static let description = IntentDescription("Switch the countdown to the next step of your trip.")
    static let isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "tick.onMyWayAt")
        for a in Activity<TripAttributes>.activities {
            var s = a.content.state
            guard s.stage == "leave" else { continue }
            s.stage = "riding"
            s = s.moved(to: Date())
            await a.update(ActivityContent(state: s, staleDate: s.arrive.addingTimeInterval(15 * 60)))
        }
        return .result()
    }
}

extension TripAttributes.ContentState {
    /// The next step from this moment on.
    func moved(to now: Date) -> Self {
        var s = self
        s.steps = steps.filter { $0.at > now }
        guard let n = s.steps.first else { s.lead = "\(place.prefix(1).uppercased() + place.dropFirst()) in"; s.target = arrive; return s }
        s.from = now
        s.target = n.at
        s.lead = "\(n.name) in"
        return s
    }
}
