import SwiftUI

/// A lesson being taped: how long it's been, the teacher's voice as moving marks, one big
/// button, and the words as they're said.
struct LiveView: View {
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.scenePhase) private var phase
    @State private var flash = false
    private var big: CGFloat { min(150, (UIScreen.main.bounds.width - 2 * Look.side) / 2.66) }

    var body: some View {
        let r = app.rec
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TopLine(text: IL.longDate(IL.today))
                VStack(alignment: .leading, spacing: 0) {
                    Text(lead(r)).face(.title).contentTransition(.opacity).animation(Look.quick, value: r.lesson?.id)
                        .frame(minHeight: 46, alignment: .bottomLeading).padding(.top, 22)
                    if r.lesson != nil { CountUp(rec: r, size: big).padding(.top, -big * 0.1).padding(.leading, -big * 0.045) }
                    else if let n = r.next {
                        TimelineView(.periodic(from: .now, by: 1)) { _ in BigCount(seconds: Double(n.start * 60) - IL.nowSec, size: big) }
                            .padding(.top, -big * 0.1).padding(.leading, -big * 0.045)
                    }
                    Text(line(r)).face(.body).foregroundStyle(pal.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44, alignment: .topLeading).padding(.top, -4)
                }
                .padding(.horizontal, Look.side)
                LiveTape(rec: r, flash: flash)
                if r.lesson != nil {
                    Button {
                        r.mark()
                        flash = true
                        withAnimation(.easeOut(duration: 0.7).delay(0.15)) { flash = false }
                    } label: { Text("This is on the test") }
                        .buttonStyle(MainButton()).padding(.horizontal, Look.side).padding(.top, 14)
                        .accessibilityHint("Remembers this moment")
                    words(r).padding(.horizontal, Look.side).padding(.top, 18)
                }
                VStack(alignment: .leading, spacing: 0) {
                    if !app.slots(IL.today).isEmpty {
                        SwitchLine(label: "The whole day", note: r.wholeDay ? dayNote : "Only this lesson.", on: r.wholeDay) { r.setDay($0) }
                    }
                    HStack(spacing: 28) {
                        Button("Stop") { stop() }.face(.body, .medium).foregroundStyle(pal.ink).frame(minHeight: 52)
                        if r.lesson != nil { Button("Don’t keep this one") { Buzz.tap(); withAnimation(Look.quick) { r.skip() } }.face(.body).foregroundStyle(pal.dim).frame(minHeight: 52) }
                    }
                }
                .padding(.horizontal, Look.side).padding(.top, 14)
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(pal.ink)
        .onAppear { r.look(true) }
        .onDisappear { r.look(false) }
        .onChange(of: phase) { _, p in r.look(p == .active) }
    }

    private func lead(_ r: Rec) -> String {
        if r.phase == .paused { return "Paused by a call" }
        if let l = r.lesson { return l.subject.isEmpty ? "Taping" : "Taping \(l.name)" }
        return r.next.map { "\(Subjects.name($0.subject)) in" } ?? "Done for today"
    }
    private func line(_ r: Rec) -> String {
        if r.phase == .paused { return "It goes on by itself when the call ends." }
        let then = r.wholeDay ? r.next.map { ", then \(Subjects.name($0.subject)) at \(IL.hhmm($0.start))" } ?? ", then you’re done" : ""
        if r.lesson != nil {
            guard let s = r.slot else { return "Stops when you say so." }
            return "Until \(IL.hhmm(s.end))\(then)."
        }
        return "The break isn’t taped. You can close the app."
    }
    private var dayNote: String { app.slots(IL.today).last.map { "Every lesson until \(IL.hhmm($0.end)), without the breaks." } ?? "" }

    /// The last sentences, moving up as new ones come; the one being said is white.
    @ViewBuilder private func words(_ r: Rec) -> some View {
        let l = Array((r.said + r.saying).suffix(5))
        if l.isEmpty {
            Text("Listening. The words show up here.").face(.body).foregroundStyle(pal.faint).frame(maxWidth: .infinity, minHeight: 150, maxHeight: 150, alignment: .topLeading)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(l.enumerated()), id: \.element.t) { i, w in
                    Text(w.s).face(.lead).foregroundStyle(i == l.count - 1 ? pal.ink : pal.ink.opacity(0.46))
                        .fixedSize(horizontal: false, vertical: true).transition(.opacity)
                }
            }
            .hebrew()
            .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 150, alignment: .bottomLeading)
            .environment(\.layoutDirection, .rightToLeft)
            .clipped()
            .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.42)], startPoint: .top, endPoint: .bottom) }
            .animation(.easeOut(duration: 0.22), value: l.map(\.t))
        }
    }
    private func stop() {
        let day = app.rec.wholeDay
        Buzz.firm()
        withAnimation(Look.quick) { app.rec.stop() }
        app.offerUndo("Stopped") { Task { await app.rec.start(day: day, app) } }
    }
}

/// Minutes and seconds going up, smoothly between the pieces of sound that arrive.
private struct CountUp: View {
    let rec: Rec
    let size: CGFloat
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { t in
            let s = max(0, Int(rec.seconds + min(0.6, max(0, t.date.timeIntervalSince(rec.waveAt)))))
            Text(s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60))
                .face(.number(s >= 3600 ? size * 0.72 : size)).contentTransition(.numericText()).animation(.snappy(duration: 0.3), value: s)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
    }
}

/// What was just said on the left of the hand, what's still ahead until the bell on the right.
struct LiveTape: View {
    let rec: Rec
    var flash = false
    var tall: CGFloat = 62
    @Environment(\.pal) private var pal
    @Environment(\.accessibilityReduceMotion) private var still
    private let per: CGFloat = 24, base: CGFloat = 82 // points for a second

    var body: some View {
        TimelineView(.animation(minimumInterval: still ? 0.5 : nil, paused: rec.phase != .on)) { t in
            let on = rec.lesson != nil
            let s = rec.seconds + (on ? min(0.25, max(0, t.date.timeIntervalSince(rec.waveAt))) : 0)
            let w = rec.wave, sorted = w.sorted()
            let lo = Double(sorted[safe: sorted.count / 10] ?? 60), hi = max(lo + 46, Double(sorted[safe: Int(Double(sorted.count) * 0.96)] ?? 120))
            let bell = rec.slot.map { Double($0.end * 60) - IL.nowSec }
            Canvas(rendersAsynchronously: false) { ctx, size in
                let hx = size.width * 0.66
                func bar(_ x: CGFloat, _ h: CGFloat, _ o: Double) { ctx.fill(Path(roundedRect: CGRect(x: x - 1.5, y: base - h, width: 3, height: h), cornerRadius: 1.5), with: .color(pal.ink.opacity(o))) }
                if on {
                    for (i, b) in w.enumerated() {
                        let x = hx - CGFloat(s - (rec.seconds - Double(w.count - 1 - i) * 0.25)) * per
                        guard x > -4, x < hx - 1 else { continue }
                        bar(x, max(5, CGFloat(min(1, max(0, (Double(b) - lo) / (hi - lo)))) * tall), 0.4 + 0.55 * Double(x / hx))
                    }
                    for m in rec.lesson?.marks ?? [] {
                        let x = hx - CGFloat(s - m) * per
                        if x > -6, x < hx + 4 { ctx.fill(Path(ellipseIn: CGRect(x: x - 3, y: base - tall - 14, width: 6, height: 6)), with: .color(pal.ink)) }
                    }
                }
                // ahead: quiet marks, until the bell
                let step: CGFloat = 6, shift = CGFloat((s * Double(per)).truncatingRemainder(dividingBy: Double(step)))
                let end = bell.map { hx + CGFloat($0) * per } ?? .infinity
                var x = hx + step - (on ? shift : 0)
                while x < min(size.width + 4, end) { bar(x, 5, 0.24); x += step }
                if end > hx, end < size.width + 30, let e = rec.slot?.end {
                    bar(end, 34, 0.9)
                    ctx.draw(Text(IL.hhmm(e)).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(pal.faint), at: CGPoint(x: end, y: base + 18), anchor: .center)
                }
                let g: CGFloat = flash ? 10 : 0
                ctx.fill(Path(roundedRect: CGRect(x: hx - 1.5 - g / 4, y: base - tall - 6 - g, width: 3 + g / 2, height: tall + 14 + g), cornerRadius: 1.5 + g / 4), with: .color(Palette.now))
            }
        }
        .frame(height: base + 30)
        .accessibilityHidden(true)
    }
}
