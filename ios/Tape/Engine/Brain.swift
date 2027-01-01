import Foundation

/// Asks the website's server, where Claude reads the words of a lesson (never the sound).
enum Brain {
    struct Trouble: Error { let text: String; let stop: Bool; var detail = "" }

    /// `next`: the days you have this subject again, so "for next lesson" becomes a date.
    static func read(_ id: String, dk: String, next: [String], _ supa: Supa) async throws -> (notes: Notes, cut: [[Int]]) {
        let j = try await ask(["do": "notes", "id": .str(id), "dk": .str(dk), "next": .arr(next.map { .str($0) })], supa, 150)
        guard let n = j["notes"], var notes = try? JSONDecoder().decode(Notes.self, from: n.data) else { throw Trouble(text: "Claude’s answer didn’t arrive whole.", stop: false) }
        notes.at = await Base.ms
        let cut = (j["cut"]?.array ?? []).compactMap { p -> [Int]? in
            guard let a = p.array, a.count == 2, let x = a[0].int, let y = a[1].int, x <= y else { return nil }
            return [x, y]
        }
        return (notes, cut)
    }
    static func exam(_ subject: String, _ lessons: [String], _ supa: Supa) async throws -> Exam {
        let j = try await ask(["do": "exam", "subject": .str(subject), "lessons": .arr(lessons.map { .str($0) })], supa, 290)
        guard let e = j["exam"], let x = try? JSONDecoder().decode(Exam.self, from: e.data) else { throw Trouble(text: "The test didn’t arrive whole. Try again.", stop: false) }
        return x
    }

    /// How much of the money is used, in dollars (nothing when Claude isn't switched on for this account).
    static func spent(_ supa: Supa) async -> (used: Double, limit: Double)? {
        guard let j = try? await ask(["do": "spent"], supa, 15), j["may"]?.bool == true, let a = j["spent"]?.double, let b = j["limit"]?.double else { return nil }
        return (a, b)
    }

    private static func ask(_ body: [String: JSON], _ supa: Supa, _ wait: Double) async throws -> JSON {
        var r = URLRequest(url: Supa.site.appendingPathComponent("api/tape"))
        r.httpMethod = "POST"
        r.timeoutInterval = wait
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(try await supa.validToken())", forHTTPHeaderField: "Authorization")
        r.httpBody = JSON.obj(body).data
        let (d, resp) = try await URLSession.shared.data(for: r)
        let j = JSON.parse(d) ?? .null
        guard (resp as? HTTPURLResponse)?.statusCode == 200, j["ok"]?.bool == true else {
            let d = "\((resp as? HTTPURLResponse)?.statusCode ?? 0) " + (j["detail"]?.string ?? j["why"]?.string ?? "")
            switch j["why"]?.string {
            case "allowed": throw Trouble(text: "Claude isn’t switched on for this account. Your own Claude can read your lessons.", stop: true, detail: d)
            case "budget": throw Trouble(text: "The money for Claude is used up. Your own Claude can still read your lessons.", stop: true, detail: d)
            default: throw Trouble(text: j["error"]?.string ?? "Claude couldn’t be reached.", stop: false, detail: d)
            }
        }
        return j
    }
}
