import ActivityKit
import AppIntents
import Foundation

/// The lock screen and the Dynamic Island while a lesson is on tape (or before the first one).
struct TapeAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        enum Mode: String, Codable { case on, waiting, paused, ready }
        var mode: Mode
        var name: String         // "Physics"
        var from: Date           // when it started (the clock counts up from here)
        var to: Date?            // the bell
        var marks = 0            // how often you pressed "On the test"
        var next: String? = nil  // "Then Math at 09:45"
    }
    var day: String
}

/// Buttons outside the app run inside the app itself. The app fills these in when it starts.
@MainActor
enum FromTape {
    static var record: ((Bool) async -> String)? // whole day?
    static var stop: (() async -> Void)?
    static var mark: (() async -> Void)?
    static var play: (() async -> String)?
    static var tick: ((String) async -> Void)?
}

/// "Record school": from a Shortcuts automation, Siri, Control Center or the lock screen.
/// It follows your timetable by itself until the last lesson ends.
struct RecordDayIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Record school"
    static let description = IntentDescription("Tapes today’s lessons by your timetable, one by one, without the breaks. Stops after the last one.")
    init() {}
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = await FromTape.record?(true) ?? "Open Tape once first."
        return .result(dialog: IntentDialog(stringLiteral: s))
    }
}

/// Just this lesson.
struct RecordLessonIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Record this lesson"
    static let description = IntentDescription("Starts taping now. It files the lesson by your timetable.")
    init() {}
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = await FromTape.record?(false) ?? "Open Tape once first."
        return .result(dialog: IntentDialog(stringLiteral: s))
    }
}

struct StopTapeIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop recording"
    init() {}
    func perform() async throws -> some IntentResult { await FromTape.stop?(); return .result() }
}

/// "On the test": remembers this second of the lesson.
struct MarkIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "This is on the test"
    static let description = IntentDescription("Marks this moment of the lesson that’s being taped.")
    init() {}
    func perform() async throws -> some IntentResult { await FromTape.mark?(); return .result() }
}

/// Plays the short versions of your last school day.
struct PlayDayIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play my lessons"
    static let description = IntentDescription("Plays the 10-minute versions of your last school day.")
    init() {}
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = await FromTape.play?() ?? "Open Tape once first."
        return .result(dialog: IntentDialog(stringLiteral: s))
    }
}
