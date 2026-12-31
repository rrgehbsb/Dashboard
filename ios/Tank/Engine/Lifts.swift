import Foundation

/// What the weight sits on. It decides how the ruler steps, and if plates are drawn.
enum Gear: String, CaseIterable {
    case bar, hands, machine, body
    var name: String { switch self { case .bar: "Barbell"; case .hands: "Dumbbells"; case .machine: "Machine or cable"; case .body: "Your own weight" } }
}

/// The lifts most people do, so a workout is picked instead of typed. It's a list to choose from:
/// a new account starts empty.
struct Known: Identifiable, Hashable {
    let name: String
    let gear: Gear
    let sets: Int
    let lo: Int
    let hi: Int
    var id: String { name }
    init(_ name: String, _ gear: Gear, _ sets: Int, _ lo: Int, _ hi: Int) { self.name = name; self.gear = gear; self.sets = sets; self.lo = lo; self.hi = hi }
}

struct Split: Identifiable {
    struct Day: Identifiable {
        let name: String
        let on: [String]    // ticked from the start
        let off: [String]   // offered
        var id: String { name }
    }
    let name: String
    let note: String
    let days: [Day]
    var id: String { name }
}

enum Lifts {
    static let all: [Known] = [
        Known("Bench press", .bar, 3, 6, 8), Known("Incline bench press", .bar, 3, 6, 10), Known("Incline dumbbell press", .hands, 3, 8, 12), Known("Dumbbell bench press", .hands, 3, 8, 12),
        Known("Chest press", .machine, 3, 8, 12), Known("Cable fly", .machine, 3, 10, 15), Known("Dips", .body, 3, 6, 12), Known("Push-ups", .body, 3, 10, 20),
        Known("Overhead press", .bar, 3, 6, 10), Known("Shoulder press", .hands, 3, 8, 12), Known("Lateral raise", .hands, 3, 12, 15), Known("Rear delt fly", .hands, 3, 12, 15), Known("Face pull", .machine, 3, 12, 15),
        Known("Triceps pushdown", .machine, 3, 10, 15), Known("Overhead triceps extension", .machine, 3, 10, 15), Known("Skull crusher", .bar, 3, 8, 12),
        Known("Pull-ups", .body, 3, 5, 10), Known("Chin-ups", .body, 3, 5, 10), Known("Lat pulldown", .machine, 3, 8, 12), Known("Barbell row", .bar, 3, 8, 10), Known("Dumbbell row", .hands, 3, 8, 12), Known("Cable row", .machine, 3, 8, 12), Known("Shrugs", .hands, 3, 10, 15),
        Known("Biceps curl", .hands, 3, 8, 12), Known("Hammer curl", .hands, 3, 10, 12), Known("Barbell curl", .bar, 3, 8, 12), Known("Preacher curl", .machine, 3, 8, 12),
        Known("Squat", .bar, 3, 5, 8), Known("Front squat", .bar, 3, 5, 8), Known("Leg press", .machine, 3, 8, 12), Known("Hack squat", .machine, 3, 8, 12), Known("Lunges", .hands, 3, 8, 12), Known("Bulgarian split squat", .hands, 3, 8, 12), Known("Leg extension", .machine, 3, 10, 15),
        Known("Deadlift", .bar, 3, 4, 6), Known("Romanian deadlift", .bar, 3, 8, 10), Known("Leg curl", .machine, 3, 10, 15), Known("Hip thrust", .bar, 3, 8, 12), Known("Calf raise", .machine, 3, 10, 15), Known("Hip abduction", .machine, 3, 12, 15),
        Known("Hanging leg raise", .body, 3, 8, 15), Known("Cable crunch", .machine, 3, 10, 15), Known("Sit-ups", .body, 3, 10, 20)
    ]
    static func known(_ name: String) -> Known? { let n = name.trimmingCharacters(in: .whitespaces).lowercased(); return all.first { $0.name.lowercased() == n } }

    private static let push = Split.Day(name: "Push", on: ["Bench press", "Incline dumbbell press", "Lateral raise", "Triceps pushdown"], off: ["Overhead press", "Shoulder press", "Dips", "Cable fly", "Push-ups"])
    private static let pull = Split.Day(name: "Pull", on: ["Pull-ups", "Barbell row", "Face pull", "Biceps curl"], off: ["Lat pulldown", "Cable row", "Dumbbell row", "Hammer curl"])
    private static let legs = Split.Day(name: "Legs", on: ["Squat", "Romanian deadlift", "Leg curl", "Calf raise"], off: ["Leg press", "Leg extension", "Lunges", "Hip thrust"])
    static let splits: [Split] = [
        Split(name: "Push, pull, legs", note: "Three workouts, one after the other.", days: [push, pull, legs]),
        Split(name: "Upper and lower", note: "Two workouts that take turns.", days: [
            Split.Day(name: "Upper", on: ["Bench press", "Barbell row", "Overhead press", "Lat pulldown", "Biceps curl"], off: ["Incline dumbbell press", "Pull-ups", "Dips", "Lateral raise", "Triceps pushdown"]),
            Split.Day(name: "Lower", on: ["Squat", "Romanian deadlift", "Leg press", "Leg curl", "Calf raise"], off: ["Deadlift", "Leg extension", "Lunges", "Hip thrust"])]),
        Split(name: "Full body", note: "Everything, two versions that take turns.", days: [
            Split.Day(name: "Full body A", on: ["Squat", "Bench press", "Barbell row", "Lateral raise"], off: ["Leg press", "Incline dumbbell press", "Lat pulldown", "Biceps curl"]),
            Split.Day(name: "Full body B", on: ["Deadlift", "Overhead press", "Pull-ups", "Leg curl"], off: ["Hip thrust", "Dips", "Cable row", "Triceps pushdown"])])
    ]

    /// What a name you typed yourself is done with.
    static func gear(_ name: String) -> Gear {
        if let k = known(name) { return k.gear }
        let n = name.lowercased()
        func has(_ w: [String]) -> Bool { w.contains { n.contains($0) } }
        if has(["pull-up", "pull up", "pullup", "chin-up", "chin up", "chinup", "dips", "push-up", "push up", "pushup", "leg raise", "sit-up", "sit up", "situp", "burpee", "מתח", "מקבילים", "שכיבות", "כפיפות בטן"]) { return .body }
        if has(["cable", "machine", "smith", "leg press", "leg curl", "leg extension", "pulldown", "pull down", "pushdown", "calf", "pec", "hack", "face pull", "מכונ", "כבל", "פולי"]) { return .machine }
        if has(["dumbbell", "dumbell", "db ", " db", "goblet", "arnold", "משקולות יד", "משקוליות"]) { return .hands }
        if has(["barbell", "bench", "squat", "deadlift", "overhead", "military", "hip thrust", "rdl", "clean", "snatch", "row", "לחיצת חזה", "סקוואט", "דדליפט", "חתירה"]) { return .bar }
        if has(["curl", "raise", "fly", "lunge", "press", "shrug", "כתפיים"]) { return .hands }
        return .machine
    }

    /// The first time you do a lift the ruler starts here (the empty bar, light dumbbells).
    static func start(_ g: Gear) -> Double { switch g { case .bar: 20; case .hands: 8; case .machine: 20; case .body: 0 } }

    static let bar = 20.0
    static let discs: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]
    /// The plates for one side of the bar, biggest first.
    static func plates(_ w: Double) -> [Double] {
        var left = (w - bar) / 2, out: [Double] = []
        for d in discs { while left >= d - 0.001, out.count < 10 { out.append(d); left -= d } }
        return out
    }
}
