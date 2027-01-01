import AVFoundation
import Foundation

/// The listener guesses at unclear words, and guesses differently when the same sound starts a
/// moment later. So a finished lesson is heard five times, each from a slightly different start,
/// and the words most of them agree on stay. In tests with known words that took away one mistake
/// in eight. It costs time and power, so it only runs while the phone charges.
enum Again {
    /// Where each pass starts, in samples of silence before the sound (the listener works in
    /// steps of 1.28 seconds, these spread over one step).
    static let starts = [0, 4096, 8192, 12288, 16384]

    /// Hears a pressed tape once more. Nil when `stop` says so, or when the sound can't be read.
    static func pass(_ url: URL, _ ear: Ear, start: Int, stop: () -> Bool) -> [Ear.Word]? {
        guard let f = try? AVAudioFile(forReading: url), Int(f.processingFormat.sampleRate) == Ear.rate, f.length > 0,
              let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(Ear.rate * 10)) else { return nil }
        var gain = Gain(), low = LowCut(), out: [Ear.Word] = []
        ear.reset()
        if start > 0 { out += ear.heard([Float](repeating: 0, count: start)).joined() }
        while f.framePosition < f.length {
            if stop() { ear.reset(); return nil }
            guard (try? f.read(into: b)) != nil, b.frameLength > 0, let p = b.floatChannelData?[0] else { ear.reset(); return nil }
            var x = Array(UnsafeBufferPointer(start: p, count: Int(b.frameLength)))
            low.apply(&x); gain.apply(&x)
            out += ear.heard(x).joined()
        }
        out += ear.finished().joined()
        ear.reset()
        let late = Double(start) / Double(Ear.rate)
        return out.map { Ear.Word(w: $0.w, t: max(0, $0.t - late), e: max(0, $0.e - late)) }
    }

    /// All passes and the vote. Each finished pass is saved in `half`, so a stop costs little.
    static func hear(_ url: URL, half: URL, stop: () -> Bool) -> [Ear.Word]? {
        var done = (try? Data(contentsOf: half)).flatMap { try? JSONDecoder().decode([[Ear.Word]].self, from: $0) } ?? []
        if done.count < starts.count {
            guard let ear = Ear() else { return nil }
            for s in starts.dropFirst(done.count) {
                guard let p = pass(url, ear, start: s, stop: stop) else { return nil }
                done.append(p)
                try? JSONEncoder().encode(done).write(to: half, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        }
        return vote(done)
    }

    /// One place in the lesson and what each pass heard there (nil: nothing).
    private struct Spot { var t: Double; var heard: [Ear.Word?]; var keys: [String] }

    /// Only the letters and digits count when two passes are compared.
    private static func key(_ w: String) -> String { String(w.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }) }

    static func vote(_ passes: [[Ear.Word]]) -> [Ear.Word] {
        let all = passes.map { $0.map { ($0, key($0.w)) }.filter { !$0.1.isEmpty } }
        guard var spots = all.first?.map({ Spot(t: $0.0.t, heard: [$0.0], keys: [$0.1]) }) else { return [] }
        for (k, p) in all.enumerated().dropFirst() {
            var out: [Spot] = [], i = 0, j = 0
            // about a minute at a time, cut where nobody talks
            while i < spots.count || j < p.count {
                var n = spots.count
                if i < spots.count, let far = spots[i...].firstIndex(where: { $0.t > spots[i].t + 60 }) {
                    let last = spots[far...].firstIndex { $0.t > spots[i].t + 90 } ?? spots.count
                    n = (far..<last).max { spots[$0].t - spots[$0 - 1].t < spots[$1].t - spots[$1 - 1].t } ?? far
                }
                var m = p.count
                if n < spots.count { let edge = (spots[n - 1].t + spots[n].t) / 2; m = p[j...].firstIndex { $0.0.t >= edge } ?? p.count }
                out += line(Array(spots[i..<n]), Array(p[j..<m]), k)
                i = n; j = m
            }
            spots = out
        }
        var words: [Ear.Word] = []
        for s in spots {
            var votes: [(key: String, n: Int)] = []
            for x in s.keys { if let i = votes.firstIndex(where: { $0.key == x }) { votes[i].n += 1 } else { votes.append((x, 1)) } }
            guard let top = votes.reduce(nil as (key: String, n: Int)?, { a, b in a == nil || b.n > a!.n ? b : a }), !top.key.isEmpty else { continue }
            // the same word can come with and without a comma: the usual way wins
            let same = s.heard.compactMap { $0 }.filter { key($0.w) == top.key }
            var ways: [(w: Ear.Word, n: Int)] = []
            for x in same { if let i = ways.firstIndex(where: { $0.w.w == x.w }) { ways[i].n += 1 } else { ways.append((x, 1)) } }
            guard var w = ways.reduce(nil as (w: Ear.Word, n: Int)?, { a, b in a == nil || b.n > a!.n ? b : a })?.w else { continue }
            if let l = words.last { w.t = max(w.t, l.t + 0.01); w.e = max(w.e, w.t + 0.05) }
            words.append(w)
        }
        return words
    }

    /// Lines up one more pass with what's there already: the same word at about the same time.
    private static func line(_ a: [Spot], _ b: [(Ear.Word, String)], _ k: Int) -> [Spot] {
        let n = a.count, m = b.count, w = m + 1, miss: Float = 0.6
        var cost = [Float](repeating: 0, count: (n + 1) * w), way = [UInt8](repeating: 0, count: (n + 1) * w)
        for i in 0..<n { cost[(i + 1) * w] = Float(i + 1) * miss; way[(i + 1) * w] = 1 }
        for j in 0..<m { cost[j + 1] = Float(j + 1) * miss; way[j + 1] = 2 }
        if n > 0, m > 0 {
            for i in 1...n {
                for j in 1...m {
                    let gap = Float(abs(b[j - 1].0.t - a[i - 1].t))
                    let both = cost[(i - 1) * w + j - 1] + (gap < 2.5 ? (a[i - 1].keys.contains(b[j - 1].1) ? 0 : 0.9) + min(gap, 2) * 0.3 : 9)
                    let up = cost[(i - 1) * w + j] + miss, left = cost[i * w + j - 1] + miss, best = min(both, up, left)
                    cost[i * w + j] = best
                    way[i * w + j] = best == both ? 0 : best == up ? 1 : 2
                }
            }
        }
        var out: [Spot] = [], i = n, j = m
        while i > 0 || j > 0 {
            switch way[i * w + j] {
            case 0: var s = a[i - 1]; s.heard.append(b[j - 1].0); s.keys.append(b[j - 1].1); out.append(s); i -= 1; j -= 1
            case 1: var s = a[i - 1]; s.heard.append(nil); s.keys.append(""); out.append(s); i -= 1
            default: out.append(Spot(t: b[j - 1].0.t, heard: Array(repeating: nil, count: k) + [b[j - 1].0], keys: Array(repeating: "", count: k) + [b[j - 1].1])); j -= 1
            }
        }
        return out.reversed()
    }

    /// The short version, moved onto the new sentences by time.
    static func move(_ cut: [[Int]], from old: [Line], to new: [Line]) -> [[Int]] {
        guard !new.isEmpty else { return [] }
        var out: [[Int]] = []
        for c in cut where c.count == 2 && c[0] <= c[1] && c[1] < old.count {
            let a = old[c[0]].t, b = old[c[1]].e
            // a sentence belongs to the part when its middle is in it
            let inside = new.indices.filter { let x = (new[$0].t + new[$0].e) / 2; return x >= a - 0.2 && x <= b + 0.2 }
            guard let f = inside.first, let l = inside.last else { continue }
            if let p = out.last, f <= p[1] + 1 { out[out.count - 1][1] = max(p[1], l) } else { out.append([f, l]) }
        }
        return out
    }
}

/// "Stop now", readable from any thread.
final class Halt: @unchecked Sendable {
    private let lock = NSLock()
    private var stop = false
    var on: Bool {
        get { lock.lock(); defer { lock.unlock() }; return stop }
        set { lock.lock(); stop = newValue; lock.unlock() }
    }
}
