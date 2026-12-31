import AppIntents
import Foundation

/// What the widgets know: the next days, already worked out by the app and left in the shared
/// folder. Widgets only read it, so they can never disagree with the app or lose a change.
struct TickSnap: Codable {
    /// The sentence from this minute on ("Leave in" + a countdown, or a time of day).
    struct Say: Codable, Hashable {
        var from: Int            // minutes after midnight
        var lead: String
        var target: Double? = nil // counts down to this second of the day…
        var clock: Int? = nil    // …or shows this time
        var line: String
    }
    struct Name: Codable, Hashable { var at: Int; var text: String; var level: Int }
    struct Day: Codable {
        var dk: String
        var says: [Say]
        var marks: String        // one digit per 5 minutes (see `Level`)
        var names: [Name]
        var leave: Int?
        var out: Int?
    }
    struct Todo: Codable, Hashable, Identifiable {
        var id: String           // dk#index, or hw:<id>
        var text: String
        var note: String?
        var done: Bool
    }
    var made = Date()
    var days: [Day] = []
    var todos: [Todo] = []
    var more = 0                 // open ones that don't fit in the list above
    var shift: Double = 0        // only when testing with a pretend time
    static let file = "tick"

    static func read() -> TickSnap? { Box.read(TickSnap.self, file) }
    func day(_ dk: String) -> Day? { days.first { $0.dk == dk } }
    func say(_ dk: String, _ minute: Int) -> Say? { day(dk)?.says.last { $0.from <= minute } }
}

/// The height and strength of one mark on the ruler, the same numbers as in the app.
enum Level: Int {
    case free = 0, hour, trip, task, study, routine, school, rest, sleep
    var height: Double { switch self { case .free: 8; case .hour: 14; case .trip: 20; case .task: 24; case .study: 28; case .routine: 34; case .school: 40; case .rest: 16; case .sleep: 8 } }
    var opacity: Double { switch self { case .free, .sleep: 0.28; case .hour: 0.5; case .rest: 0.6; default: 0.95 } }
}

/// Buttons on widgets run inside the app itself (it wakes quietly), so there's one place that
/// changes your lists. The app fills these in when it starts.
@MainActor
enum FromWidget {
    static var tick: ((String, String) async -> Void)?
    static var add: (() -> Void)?
    static var leave: (() async -> String)?
    static var riding: (() async -> Void)?
}

/// Tick a to-do on the Home Screen.
struct TickTodoIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Tick a to-do"
    static let isDiscoverable = false
    @Parameter(title: "To-do") var id: String
    @Parameter(title: "Text") var text: String
    init() {}
    init(_ t: TickSnap.Todo) { id = t.id; text = t.text }
    func perform() async throws -> some IntentResult {
        await FromWidget.tick?(id, text)
        return .result()
    }
}

/// Opens the add box (Control Center, the lock screen, Siri).
struct AddIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Tick"
    static let description = IntentDescription("Opens the add box: a to-do, homework or a test.")
    static let openAppWhenRun = true
    init() {}
    @MainActor func perform() async throws -> some IntentResult {
        FromWidget.add?()
        return .result()
    }
}
