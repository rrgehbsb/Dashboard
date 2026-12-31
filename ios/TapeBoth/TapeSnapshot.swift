import Foundation

/// What Tape's widgets know (the app leaves it in the shared folder).
struct TapeFacts: Codable, Equatable {
    struct Row: Codable, Hashable, Identifiable {
        var id: String
        var name: String
        var title: String
        var minutes: Int
        var heard: Bool
    }
    var dk = ""               // your last school day on tape
    var seconds = 0.0         // its short version, all lessons together
    var rows: [Row] = []
    var marks: [Double] = []  // the day's tape, drawn small
    var first: Int? = nil     // the next lesson that could be taped (minutes)
    var firstName = ""
    var firstDay = ""
    var playing = false
    var shift = 0.0
    static let file = "tape"
    static func read() -> TapeFacts? { Box.read(TapeFacts.self, file) }
}
