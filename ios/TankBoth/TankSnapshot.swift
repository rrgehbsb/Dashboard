import Foundation

/// What Tank's widgets know (the app leaves it in the shared folder).
struct TankFacts: Codable, Equatable {
    struct Quick: Codable, Hashable, Identifiable { var id: String; var name: String; var kcal: Int }
    var dk = ""                 // the day the food is about
    var kcal = 0
    var protein = 0
    var goalKcal: Int? = nil
    var goalProtein: Int? = nil
    var quick: [Quick] = []     // your usual food around now
    var food = true             // this account counts food / trains
    var gym = true
    // the next workout
    var workout = ""
    var lift = ""
    var big = ""
    var unit = ""
    var todo = ""
    var then: [String] = []     // the lifts after it
    var trained = ""            // the last day this week's workout was finished
    var shift = 0.0
    static let file = "tank"
    static func read() -> TankFacts? { Box.read(TankFacts.self, file) }
    /// A new day starts empty.
    func on(_ day: String) -> TankFacts { var f = self; if dk != day { f.kcal = 0; f.protein = 0 }; return f }
    /// Still to eat (nil without a goal, or when you're there).
    var left: Int? { goalKcal.flatMap { $0 > kcal ? $0 - kcal : nil } }
}
