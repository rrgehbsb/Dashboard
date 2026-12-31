import ActivityKit
import AppIntents
import Foundation

/// The lock screen while you train: the next set, or how long you still rest.
struct TankAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        enum Mode: String, Codable { case set, rest, done }
        var mode: Mode
        var lift: String            // "Bench press"
        var big: String             // "82.5", or the reps with your own weight, or the minutes when it's done
        var unit: String            // "kg", "kg each", "reps", "min"
        var todo: String            // "8 reps"
        var count: String           // "set 2 of 3"
        var from: Date? = nil       // the rest
        var until: Date? = nil
        var got: Int? = nil         // reps of the set you just did

        /// "8 reps, set 2 of 3", with the weight in front of it while you rest.
        func line(resting: Bool) -> String {
            let s = [resting ? "\(big) \(unit)" : "", todo, mode == .done ? "" : count].filter { !$0.isEmpty }.joined(separator: ", ")
            return s.prefix(1).uppercased() + s.dropFirst()
        }
    }
    var day: String
}

/// Buttons outside the app run inside the app itself. The app fills these in when it starts.
@MainActor
enum FromTank {
    static var done: (() async -> Void)?
    static var got: ((Int) async -> Void)?
    static var start: (() async -> String)?
    static var eat: ((String) async -> String)?
    static var again: ((String) async -> Void)?
    static var open: (() -> Void)?
}

/// The tick on the lock screen: this set is done, and the rest starts.
struct SetDoneIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Set done"
    static let description = IntentDescription("Writes down the set you just did and starts the rest.")
    init() {}
    func perform() async throws -> some IntentResult { await FromTank.done?(); return .result() }
}

/// One rep less or more than planned.
struct GotIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Change the reps"
    static let isDiscoverable = false
    @Parameter(title: "Reps") var by: Int
    init() {}
    init(_ by: Int) { self.by = by }
    func perform() async throws -> some IntentResult { await FromTank.got?(by); return .result() }
}

/// For an automation: "When I arrive at the gym". The first set shows up on the lock screen.
struct StartGymIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start my workout"
    static let description = IntentDescription("Puts your next workout on the lock screen, set by set.")
    init() {}
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = await FromTank.start?() ?? "Open Tank once first."
        return .result(dialog: IntentDialog(stringLiteral: s))
    }
}

/// "Log food with Tank": Siri asks what you ate.
struct EatIntent: AppIntent {
    static let title: LocalizedStringResource = "Log food"
    static let description = IntentDescription("Say what you ate. Tank works out what’s in it.")
    @Parameter(title: "Food", requestValueDialog: "What did you eat?") var food: String
    init() {}
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = await FromTank.eat?(food) ?? "Open Tank once first."
        return .result(dialog: IntentDialog(stringLiteral: s))
    }
}

/// One of your usual foods, straight from the home screen.
struct EatAgainIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Eat it again"
    static let isDiscoverable = false
    @Parameter(title: "Food") var id: String
    init() {}
    init(_ id: String) { self.id = id }
    func perform() async throws -> some IntentResult { await FromTank.again?(id); return .result() }
}

/// Control Center and the lock screen: opens Tank with the keyboard ready.
struct OpenEatIntent: AppIntent {
    static let title: LocalizedStringResource = "What did you eat?"
    static let openAppWhenRun = true
    init() {}
    func perform() async throws -> some IntentResult { await MainActor.run { FromTank.open?() }; return .result() }
}
