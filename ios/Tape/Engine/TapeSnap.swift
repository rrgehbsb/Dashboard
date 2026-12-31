import Foundation
import WidgetKit

@MainActor
enum TapeSnap {
    private static var last: TapeFacts?
    private static var waiting: Task<Void, Never>?
    static func soon(_ m: TapeModel) {
        waiting?.cancel()
        waiting = Task { try? await Task.sleep(nanoseconds: 800_000_000); if !Task.isCancelled { write(m) } }
    }
    static func write(_ m: TapeModel) {
        guard m.signedIn || m.demo else { return }
        var f = TapeFacts()
        if let dk = m.tapes.lastDay {
            let r = m.reel(day: dk)
            f.dk = dk; f.seconds = r.length
            f.rows = m.tapes.on(dk).map { .init(id: $0.id, name: $0.name, title: $0.title, minutes: max(1, Int((r.length(of: $0.id) / 60).rounded())), heard: $0.heard) }
            let on = m.deck.isOn(r.key), u = on ? m.deck.now : Deck.saved(r.key, r.length)
            if u > 1, u < r.length - 1, let s = r.spot(u) {
                f.lesson = m.tapes.all[s.id]?.name
                f.left = (r.length - u).rounded()
                if on, m.deck.playing { f.ends = Date().addingTimeInterval(m.deck.left) }
            } else if on, m.deck.playing { f.lesson = r.spot(u).flatMap { m.tapes.all[$0.id]?.name }; f.left = r.length; f.ends = Date().addingTimeInterval(m.deck.left) }
            f.marks = ReelMarks(r, m, every: max(1, r.length / 60)).marks.filter { $0.at >= u - 20 }.map { Double($0.height) }
        }
        for i in 0..<5 {
            let d = IL.add(IL.today, i)
            if let s = m.slots(d).first(where: { i > 0 || $0.end > IL.nowMin }) { f.first = s.start; f.firstName = Subjects.name(s.subject); f.firstDay = d; break }
        }
        f.shift = IL.shift
        // the second it ends wobbles a little: that's no news
        if let a = f.ends, let b = last?.ends, abs(a.timeIntervalSince(b)) < 3 { f.ends = b; f.left = last?.left ?? f.left }
        guard f != last else { return }
        last = f
        Box.write(f, TapeFacts.file)
        WidgetCenter.shared.reloadAllTimelines()
    }
    static func clear() { last = nil; Box.remove(TapeFacts.file); WidgetCenter.shared.reloadAllTimelines() }
}

/// The loudness of a reel, one mark every few seconds.
struct ReelMarks {
    struct One { var height: CGFloat; var id: String; var at: Double }
    var marks: [One] = []
    @MainActor init(_ r: Reel, _ m: TapeModel, every: Double) {
        var cache: [String: [CGFloat]] = [:]
        var u = every / 2
        while u < r.length {
            if let s = r.spot(u), let l = m.tapes.all[s.id] {
                let v = cache[s.id] ?? { let x = l.marks(max(1, Int(l.seconds / 2))); cache[s.id] = x; return x }()
                marks.append(One(height: v.isEmpty ? 0.1 : v[min(v.count - 1, Int(s.t / 2))], id: s.id, at: u))
            }
            u += every
        }
    }
}
