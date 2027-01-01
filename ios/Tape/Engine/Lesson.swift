import Foundation

/// One lesson on tape. The sound stays on the phone; everything here (not the sound) also
/// goes to your own account, one row per month, so your other devices and your Claude can read it.
struct Lesson: Codable, Identifiable, Hashable {
    enum State: String, Codable { case recording, taped, written } // running · sound is safe · words are there too

    var id: String               // "2027-01-04-0835-x7k2"
    var dk: String               // the day
    var start: Int               // when the tape starts, minutes after midnight
    var seconds: Double = 0
    var subject = ""             // as the school writes it (פיזיקה), empty when it isn't known
    var teacher = ""
    var state: State = .recording
    var marks: [Double] = []     // "on the test", seconds from the start
    var levels = Data()          // how loud it was, one byte for each second
    var notes: Notes? = nil
    var cut: [[Int]] = []        // the short version: first and last line of each part that stays
    var heard = false
    var at: Double = 0           // last change (ms), the newest wins between devices
    var gone = false             // deleted (kept as a mark, so another device doesn't bring it back)
    var ears: Int? = nil         // how many times Tape has listened to it (Again)

    var name: String { subject.isEmpty ? "Lesson" : Subjects.name(subject) }
    var end: Int { start + Int((seconds / 60).rounded()) }
    var title: String { notes?.title ?? "" }
}

/// One sentence the teacher said, and when.
struct Line: Codable, Hashable, Identifiable {
    var t: Double  // starts, seconds
    var e: Double  // ends
    var s: String
    var id: Double { t }
}

/// What came out of a lesson.
struct Notes: Codable, Hashable {
    struct Point: Codable, Hashable { var text: String; var t: Double? = nil }
    struct Ask: Codable, Hashable {
        var text: String
        var dk: String? = nil    // for when
        var t: Double? = nil     // where the teacher says it
        var tick: String? = nil  // its id in your homework or tests list, once it's there
    }
    var title = ""
    var points: [Point] = []
    var homework: [Ask] = []
    var tests: [Ask] = []
    var by = "claude"
    var at: Double = 0
}

/// A practice test: questions in your teacher's style, solutions kept apart.
struct Exam: Codable, Identifiable, Hashable {
    struct Question: Codable, Hashable { var points: Int; var text: String; var solution: String }
    var id: String
    var subject: String
    var title: String
    var minutes: Int
    var questions: [Question]
    var made: Double
    var lessons: [String] = []
    var gone = false
}

/// A lesson in the timetable that can be taped (two in a row of the same subject are one).
struct Slot: Hashable {
    var start: Int
    var end: Int
    var subject: String
    var teacher: String

    @MainActor static func day(_ school: School, _ s: School.Settings, _ dk: String, skip: Set<String>) -> [Slot] {
        guard school.holiday(dk) == nil else { return [] }
        var out: [Slot] = []
        for p in school.lessons(dk, s).periods where p.status != "cancelled" {
            guard let it = p.items.first, let a = IL.tm(p.start) else { continue }
            let b = IL.tm(p.end) ?? a + 45, name = School.norm(it.subject)
            guard !name.isEmpty, !skip.contains(name) else { continue }
            if let l = out.last, l.subject == name, a - l.end <= 5 { out[out.count - 1].end = b }
            else { out.append(Slot(start: a, end: b, subject: name, teacher: it.teacher)) }
        }
        return out
    }
}

extension Lesson {
    /// Loudness for drawing: `n` marks between 0 and 1, quiet rooms and loud ones look alike.
    func marks(_ n: Int) -> [CGFloat] {
        guard n > 0, !levels.isEmpty else { return Array(repeating: 0.08, count: max(0, n)) }
        let v = levels.map { Double($0) }, sorted = v.sorted()
        let lo = sorted[Int(Double(sorted.count - 1) * 0.08)], hi = max(lo + 12, sorted[Int(Double(sorted.count - 1) * 0.985)])
        return (0..<n).map { i in
            let a = i * v.count / n, b = max(a + 1, (i + 1) * v.count / n)
            let part = v[a..<min(b, v.count)]
            guard !part.isEmpty else { return 0.08 }
            let top = part.max() ?? 0, avg = part.reduce(0, +) / Double(part.count)
            return CGFloat(min(1, max(0.06, ((top + avg) / 2 - lo) / (hi - lo))))
        }
    }

    /// The seconds that stay in the short version.
    func kept(_ lines: [Line]) -> [ClosedRange<Double>] {
        var out: [ClosedRange<Double>] = []
        for c in cut {
            guard c.count == 2, c[0] < lines.count, c[0] <= c[1] else { continue }
            let a = max(0, lines[c[0]].t - 0.25), b = min(max(seconds, 1), lines[min(c[1], lines.count - 1)].e + 0.35)
            guard b > a else { continue }
            if let l = out.last, a <= l.upperBound + 0.6 { out[out.count - 1] = l.lowerBound...max(b, l.upperBound) } else { out.append(a...b) }
        }
        return out
    }

    static func newId(_ dk: String, _ start: Int) -> String {
        "\(dk)-\(IL.hhmm(start).replacingOccurrences(of: ":", with: ""))-\(String(UUID().uuidString.prefix(4)).lowercased())"
    }
}
