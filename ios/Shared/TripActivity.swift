import ActivityKit
import AppIntents
import Foundation

/// The lock-screen / Dynamic Island countdown for a trip. The countdown ticks by itself
/// (Text(timerInterval:)), so the app doesn't need to run in the background.
struct TripAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        /// "leave" = counting down to leaving home, "riding" = on the way, counting to arrival
        var stage: String
        /// When to leave (stage leave) or when you get there (stage riding)
        var target: Date
        /// "Bus 74 at 07:04"
        var headline: String
        /// "Train 07:34 · at school 08:24"
        var detail: String
        /// Arrival, used when "On my way" switches to riding
        var arrive: Date
        /// "school" / "home"
        var place: String
    }
    var trip: String // "to" or "home"
}

/// The "On my way" button on the lock screen: switches the countdown to the arrival time.
struct OnMyWayIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "On my way"
    static var description = IntentDescription("Switch the countdown to your arrival time.")

    init() {}

    func perform() async throws -> some IntentResult {
        for activity in Activity<TripAttributes>.activities {
            var s = activity.content.state
            guard s.stage == "leave" else { continue }
            s.stage = "riding"
            s.target = s.arrive
            await activity.update(ActivityContent(state: s, staleDate: s.arrive.addingTimeInterval(15 * 60)))
        }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "tick.onMyWayAt")
        return .result()
    }
}
