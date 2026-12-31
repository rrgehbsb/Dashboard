import Foundation

/// What plays, in order: parts of lessons joined into one tape. Your day, one lesson's short
/// version, a whole lesson, or everything since the last test: they're all a reel.
struct Reel: Equatable {
    struct Piece: Equatable { let id: String; let a: Double; let b: Double; let at: Double } // lesson, from, to, place on the reel
    let key: String
    let title: String
    private(set) var pieces: [Piece] = []
    private(set) var length = 0.0
    /// The lessons in it, and where each one starts.
    private(set) var stops: [(id: String, at: Double)] = []

    init(_ key: String, _ title: String) { self.key = key; self.title = title }
    static func == (a: Reel, b: Reel) -> Bool { a.key == b.key && a.pieces == b.pieces }

    mutating func add(_ id: String, _ parts: [ClosedRange<Double>]) {
        guard !parts.isEmpty else { return }
        if stops.last?.id != id { stops.append((id, length)) }
        for p in parts {
            pieces.append(Piece(id: id, a: p.lowerBound, b: p.upperBound, at: length))
            length += p.upperBound - p.lowerBound
        }
    }
    /// Which piece plays at `u`, and which second of the lesson that is.
    func spot(_ u: Double) -> (i: Int, id: String, t: Double)? {
        guard !pieces.isEmpty else { return nil }
        var lo = 0, hi = pieces.count - 1
        while lo < hi { let m = (lo + hi + 1) / 2; if pieces[m].at <= u { lo = m } else { hi = m - 1 } }
        let p = pieces[lo]
        return (lo, p.id, min(p.b, p.a + max(0, u - p.at)))
    }
    /// Where a second of a lesson is on this reel (the next part that's in it, when it was cut).
    func place(_ id: String, _ t: Double) -> Double? {
        var last: Double?
        for p in pieces where p.id == id {
            if t <= p.b { return p.at + max(0, t - p.a) }
            last = p.at + p.b - p.a
        }
        return last
    }
    func has(_ id: String, _ t: Double) -> Bool { pieces.contains { $0.id == id && t >= $0.a - 0.3 && t <= $0.b + 0.3 } }
    func stop(at u: Double) -> Int { max(0, (stops.lastIndex { $0.at <= u + 0.05 }) ?? 0) }
    /// How long a lesson is on this reel.
    func length(of id: String) -> Double { pieces.filter { $0.id == id }.reduce(0) { $0 + $1.b - $1.a } }
}
