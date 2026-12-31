import AppIntents
import SwiftUI
import WidgetKit

/// The next minutes, for all Tick widgets: one entry every 10 minutes and one whenever the
/// sentence changes. Countdowns tick by themselves in between.
struct Moment24: TimelineEntry {
    let date: Date
    let snap: TickSnap?
    var shift: Double = 0        // only when testing with a pretend time
    var at: Date { date.addingTimeInterval(shift) }
    var dk: String { IL.dk(at) }
    var say: TickSnap.Say? { snap?.say(dk, IL.minutes(at)) }
}

struct SnapProvider: TimelineProvider {
    func placeholder(in context: Context) -> Moment24 { .sample }
    func getSnapshot(in context: Context, completion: @escaping (Moment24) -> Void) {
        if let real = TickSnap.read() { completion(Moment24(date: Date(), snap: real, shift: real.shift)) }
        else { completion(context.isPreview ? .sample : Moment24(date: Date(), snap: nil)) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Moment24>) -> Void) {
        let real = Date()
        guard let snap = TickSnap.read() else { completion(Timeline(entries: [Moment24(date: real, snap: nil)], policy: .never)); return }
        let now = real.addingTimeInterval(snap.shift), end = now.addingTimeInterval(14 * 3600)
        var at: Set<Date> = [now]
        var t = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 600).rounded(.up) * 600)
        while t < end { at.insert(t); t.addTimeInterval(600) }
        for d in snap.days { for s in d.says { let x = IL.date(d.dk, s.from); if x > now && x < end { at.insert(x) } } }
        completion(Timeline(entries: at.sorted().map { Moment24(date: $0.addingTimeInterval(-snap.shift), snap: snap, shift: snap.shift) },
                            policy: .after(real.addingTimeInterval(12 * 3600))))
    }
}

/// The number: a countdown that runs by itself, or a time of day.
struct BigNumber: View {
    let e: Moment24
    let size: CGFloat
    var body: some View {
        Group {
            if let s = e.say {
                if let t = s.target {
                    let end = IL.date(e.dk, 0).addingTimeInterval(t - e.shift)
                    Text(timerInterval: min(e.date, end)...end, countsDown: true).multilineTextAlignment(.leading)
                } else if let c = s.clock { Text(IL.hhmm(c)).contentTransition(.numericText()) }
            }
        }
        .font(.system(size: size, weight: .semibold)).monospacedDigit().tracking(-size * 0.045)
        .lineLimit(1).minimumScaleFactor(0.45)
        .padding(.leading, -size * 0.045)
    }
}

/// The day ahead as one bar, from now on the left: white where something's on.
struct AheadRuler: View {
    let e: Moment24
    var gap: CGFloat = 5         // points between marks (one mark = 10 minutes)
    var names = true
    var hours = true
    var tall: CGFloat = 34
    var body: some View {
        Canvas { ctx, size in
            guard let snap = e.snap else { return }
            let base = size.height - (hours ? 17 : 0)
            let day = snap.day(e.dk), next = snap.day(IL.add(e.dk, 1))
            let line = Array((day?.marks ?? "") + (next?.marks ?? ""))
            let now = IL.seconds(e.at) / 60
            let x = { (m: Double) -> CGFloat in 1.5 + CGFloat((m - now) / 10) * gap }
            let thick = min(14, tall * 0.42)
            ctx.fill(Path(roundedRect: CGRect(x: 0, y: base - thick, width: size.width, height: thick), cornerRadius: thick / 2), with: .color(.white.opacity(0.12)))
            var i = max(0, Int(now / 5))
            while i < line.count, x(Double(i * 5)) < size.width {
                let l = Level(rawValue: Int(String(line[i])) ?? 0) ?? .free
                var j = i + 1
                while j < line.count, line[j] == line[i] { j += 1 }
                let a = max(0, x(Double(i * 5))), b = min(size.width, x(Double(j * 5)) - 1.5)
                if l != .free, l != .hour, l != .sleep, b > a {
                    ctx.fill(Path(roundedRect: CGRect(x: a, y: base - thick, width: b - a, height: thick), cornerRadius: min(4, thick / 2)), with: .color(.white.opacity(l == .school ? 1 : l == .trip ? 0.32 : l == .rest ? 0.45 : 0.6)))
                }
                i = j
            }
            if hours {
                var m = (now / 60).rounded(.up) * 60
                while x(m) < size.width - 12 {
                    if Int(m / 60) % (gap < 4.5 ? 3 : 2) == 0, x(m) > 12 {
                        ctx.draw(Text("\(Int(m) / 60 % 24)").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.46)), at: CGPoint(x: x(m), y: base + 10))
                    }
                    m += 60
                }
            }
            if names {
                var free: CGFloat = 8
                let list = (day?.names ?? []).map { ($0, 0) } + (next?.names ?? []).map { ($0, 1440) }
                for (n, off) in list.sorted(by: { $0.0.at + $0.1 < $1.0.at + $1.1 }) {
                    let px = x(Double(n.at + off))
                    guard px >= free else { continue }
                    let t = ctx.resolve(Text(n.text).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.9)))
                    let w = t.measure(in: CGSize(width: 300, height: 20)).width
                    guard px + w < size.width + 1 else { continue }
                    ctx.draw(t, at: CGPoint(x: px, y: base - thick - 11), anchor: .leading)
                    free = px + w + 10
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The round tick of the app, small (a Toggle, so it fills at once).
struct TickToggle: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            ZStack {
                Circle().fill(.white.opacity(c.isOn ? 1 : 0.16))
                Circle().strokeBorder(.white.opacity(c.isOn ? 0 : 0.22), lineWidth: 1)
                if c.isOn { CheckShape().stroke(.black, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)).blendMode(.destinationOut) }
            }
            .compositingGroup()
            .frame(width: 19, height: 19).alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 3.5 }
            c.label.strikethrough(c.isOn).opacity(c.isOn ? 0.46 : 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct TodoLines: View {
    let snap: TickSnap
    let rows: Int
    var size: CGFloat = 16
    var gap: CGFloat = 13
    var lines = 1
    var body: some View {
        VStack(alignment: .leading, spacing: gap) {
            if snap.todos.isEmpty { Text("Nothing to do.").font(.system(size: size, weight: .medium)).foregroundStyle(.white.opacity(0.46)) }
            ForEach(snap.todos.prefix(rows)) { t in
                Toggle(isOn: t.done, intent: TickTodoIntent(t)) {
                    Text(t.text).font(.system(size: size, weight: .medium)).lineLimit(lines).minimumScaleFactor(0.8).multilineTextAlignment(.leading).foregroundStyle(.white)
                }
                .toggleStyle(TickToggle())
            }
        }
    }
}

struct Empty: View {
    var body: some View { Text("Open Tick once.").font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.62)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
}

extension Moment24 {
    static var sample: Moment24 { Moment24(date: Date(), snap: .sample, shift: TickSnap.sampleTime.timeIntervalSince(Date())) }
}
extension TickSnap {
    static let sampleTime = IL.date("2027-01-04", 379)
    /// For the widget gallery, before you've opened the app.
    static var sample: TickSnap {
        var m = [Character](repeating: "0", count: 288)
        for i in stride(from: 0, to: 288, by: 12) { m[i] = "1" }
        for i in 79..<94 { m[i] = "2" }
        for i in 94..<174 { m[i] = "6" }
        for i in 194..<206 { m[i] = "2" }
        for i in 240..<258 { m[i] = "5" }
        return TickSnap(days: [Day(dk: IL.dk(sampleTime), says: [Say(from: 0, lead: "Leave in", target: 393 * 60, clock: nil, line: "Bus 72 at 06:36. At school 07:45.")], marks: String(m),
                                   names: [Name(at: 393, text: "Bus 72", level: 2), Name(at: 470, text: "School", level: 6), Name(at: 1200, text: "Practice", level: 5)], leave: 393, out: 870)],
                        todos: [Todo(id: "1", text: "Math worksheet", note: nil, done: false), Todo(id: "2", text: "Return the library book", note: nil, done: false), Todo(id: "3", text: "Charge the laptop", note: nil, done: true)])
    }
}
