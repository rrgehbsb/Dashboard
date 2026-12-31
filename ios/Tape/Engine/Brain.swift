import Foundation

/// Asks the website's server, where Claude reads the words of a lesson (never the sound).
enum Brain {
    struct Trouble: Error { let text: String; let stop: Bool }

    static func read(_ id: String, dk: String, _ supa: Supa) async throws -> (notes: Notes, cut: [[Int]]) {
        let j = try await ask(["do": "notes", "id": .str(id), "dk": .str(dk)], supa, 150)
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
            switch j["why"]?.string {
            case "allowed": throw Trouble(text: "Claude isn’t switched on for this account.", stop: true)
            case "budget": throw Trouble(text: "This month’s money for Claude is used up.", stop: true)
            default: throw Trouble(text: j["error"]?.string ?? "Claude couldn’t be reached.", stop: false)
            }
        }
        return j
    }
}
