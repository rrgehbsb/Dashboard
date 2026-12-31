import SwiftUI

/// Sound drawn as ruler marks: tall where the teacher talks. `a` is a mark's place in the
/// short version, `b` its place in the whole lesson (a day only has short versions).
struct TapeMarks {
    struct One { var h: CGFloat; var kept: Bool; var a: Double; var b: Double }
    struct Name { var text: String; var at: Double }
    static let every = 2.0 // seconds for one mark
    var list: [One] = []
    var names: [Name] = []
    var flags: [One] = []  // "on the test"

    /// A day, or everything since the last test.
    @MainActor init(_ r: Reel, _ app: TapeModel) {
        var u = Self.every / 2
        var loud: [String: [CGFloat]] = [:]
        while u < r.length {
            if let s = r.spot(u) {
                let v = loud[s.id] ?? Self.loud(app.tapes.all[s.id]); loud[s.id] = v
                list.append(One(h: v[safe: Int(s.t / Self.every)] ?? 0.1, kept: true, a: u, b: u))
            }
            u += Self.every
        }
        names = r.stops.map { Name(text: app.tapes.all[$0.id]?.name ?? "", at: $0.at) }
        for s in r.stops { for m in app.tapes.all[s.id]?.marks ?? [] { if r.has(s.id, m), let p = r.place(s.id, m) { flags.append(One(h: 0, kept: true, a: p, b: p)) } } }
    }
    /// One lesson, short and whole.
    @MainActor init(_ l: Lesson, short: Reel) {
        let v = Self.loud(l)
        for (i, h) in v.enumerated() {
            let t = (Double(i) + 0.5) * Self.every
            list.append(One(h: h, kept: short.has(l.id, t), a: short.place(l.id, t) ?? 0, b: t))
        }
        flags = l.marks.map { One(h: 0, kept: true, a: short.place(l.id, $0) ?? 0, b: $0) }
    }
    static func loud(_ l: Lesson?) -> [CGFloat] { l?.marks(max(1, Int((l?.seconds ?? 0) / every))) ?? [] }
}

/// The tape under a fixed orange hand. `open` folds the whole lesson in and out of its short
/// version: the parts that don't matter close up like an accordion.
struct TapeFace: View, Animatable {
    var value: Double
    var marks: TapeMarks
    var open: CGFloat = 0
    var length: Double
    var tall: CGFloat = 62
    var base: CGFloat = 92
    static let per: CGFloat = 3 // points for one second
    var animatableData: CGFloat { get { open } set { open = newValue } }
    /// While folding: where the hand is in the short version and in the whole lesson.
    var hand: (a: Double, b: Double)? = nil
    @Environment(\.pal) private var pal

    var body: some View {
        let p = Double(open), folding = p > 0.001 && p < 0.999
        let at = folding ? hand.map { $0.a + ($0.b - $0.a) * p } ?? value : value
        Canvas(rendersAsynchronously: false) { ctx, size in
            let hx = Look.side
            func x(_ u: Double) -> CGFloat { hx + CGFloat(u - at) * Self.per }
            for m in marks.list {
                if !m.kept, open < 0.01 { continue }
                let px = x(m.a + (m.b - m.a) * p)
                guard px > -4, px < size.width + 4 else { continue }
                let h = max(4, m.h * tall * (m.kept ? 1 : 0.55 + 0.45 * open))
                let past = px < hx - 1.5
                let o = (m.kept ? 0.95 : 0.3 * open) * (past ? 0.36 : 1)
                ctx.fill(Path(roundedRect: CGRect(x: px - 1.25, y: base - h, width: 2.5, height: h), cornerRadius: 1.25), with: .color(pal.ink.opacity(o)))
            }
            // the minutes under it
            let every = 60.0
            var u = max(0, ((at - 20) / every).rounded(.down) * every)
            while !folding, u <= min(length + 1, at + Double(size.width / Self.per)) {
                let px = x(u)
                if u > 0 { ctx.draw(Text("\(Int(u / 60)) min").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(pal.faint), at: CGPoint(x: px, y: base + 18), anchor: .center) }
                u += every
            }
            // "on the test": a dot over that second
            for f in marks.flags {
                let px = x(f.a + (f.b - f.a) * p)
                guard px > -8, px < size.width + 8 else { continue }
                ctx.fill(Path(ellipseIn: CGRect(x: px - 3, y: base - tall - 12, width: 6, height: 6)), with: .color(pal.ink.opacity(px < hx - 1.5 ? 0.4 : 1)))
            }
            // the name of each lesson over its first mark; it fades as it reaches the hand
            for n in marks.names {
                let px = x(n.at)
                guard px > -200, px < size.width + 60 else { continue }
                let near = min(1, max(0, (px - hx - 6) / 26))
                guard near > 0 else { continue }
                var c = ctx
                c.opacity = near * 0.95
                c.draw(Text(n.text).font(.system(size: 15, weight: .medium)).foregroundStyle(pal.ink), at: CGPoint(x: px - 1, y: base - tall - 14), anchor: .leading)
            }
            ctx.fill(Path(roundedRect: CGRect(x: hx - 1.5, y: base - tall - 6, width: 3, height: tall + 14), cornerRadius: 1.5), with: .color(Palette.now))
        }
        .frame(height: base + 30)
        .accessibilityHidden(true)
    }
}

/// Keeps the ruler on what's playing, and the player where you let go of the ruler.
struct TapeRuler: View {
    let reel: Reel
    let marks: TapeMarks
    var open: Bool = false
    var hand: (a: Double, b: Double)? = nil
    let motor: RulerMotor
    @Environment(TapeModel.self) private var app

    var body: some View {
        let deck = app.deck, mine = deck.isOn(reel.key)
        PlayBar(motor: motor, length: reel.length)
            .background {
                TimelineView(.animation(paused: !(mine && deck.playing))) { t in
                    Color.clear.onChange(of: t.date) { if mine { motor.place(deck.now) } }
                }
            }
            .onAppear { fit(); app.here = reel.key }
            .onDisappear { if app.here == reel.key { app.here = nil } }
            .onChange(of: reel) { fit() }
            .onChange(of: reel.key) { _, k in app.here = k }
            .onChange(of: deck.reel?.key) { fit() }
            .onChange(of: deck.playing) { if mine { motor.place(deck.now) } }
            .accessibilityElement()
            .accessibilityLabel("The tape").accessibilityValue(IL.clock(motor.value) + " of " + IL.clock(reel.length))
            .accessibilityAdjustableAction { d in motor.glide(to: motor.value + (d == .increment ? 15 : -15)) }
    }
    private func fit() {
        motor.range = 0...max(1, reel.length)
        motor.step = TapeMarks.every; motor.bigStep = 60
        motor.edges = reel.stops.dropFirst().map(\.at) + marks.flags.map { open ? $0.b : $0.a }
        motor.place(app.deck.isOn(reel.key) ? app.deck.now : Deck.saved(reel.key, reel.length))
        motor.onSettle = { [weak app] u in
            guard let app else { return }
            if app.deck.isOn(reel.key) { app.deck.seek(u) } else { app.deck.load(reel, at: u) }
        }
    }
}

/// Play, 15 seconds back and on, and how fast.
/// Where you are in the tape: one plain bar, drag it anywhere.
struct PlayBar: View {
    let motor: RulerMotor
    let length: Double
    @Environment(\.pal) private var pal
    var body: some View {
        GeometryReader { g in
            let k = length > 0 ? min(1, max(0, motor.value / length)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(pal.ink.opacity(0.16)).frame(height: 8)
                Capsule().fill(pal.ink).frame(width: max(8, g.size.width * k), height: 8)
            }
            .frame(maxHeight: .infinity).contentShape(Rectangle())
            .rulerDrag(motor, perUnit: -max(0.01, g.size.width / max(1, length)))
        }
        .frame(height: 44).padding(.horizontal, Look.side)
    }
}

struct TapeButtons: View {
    let reel: Reel
    let motor: RulerMotor
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    static let speeds = [1, 1.25, 1.5, 1.75, 2]
    var body: some View {
        let deck = app.deck, on = deck.isOn(reel.key) && deck.playing
        HStack(spacing: 10) {
            Button { play() } label: {
                Image(systemName: on ? "pause.fill" : "play.fill").font(.system(size: 26, weight: .bold))
                    .contentTransition(.symbolEffect(.replace.offUp.byLayer, options: .speed(2)))
                    .foregroundStyle(pal.bg).offset(x: on ? 0 : 2)
                    .frame(width: 72, height: 72).background(pal.ink, in: .circle)
            }
            .buttonStyle(Press()).accessibilityLabel(on ? "Pause" : "Play")
            step("gobackward.15", -15).padding(.leading, 12)
            step("goforward.15", 15)
            Spacer(minLength: 0)
            Button {
                Buzz.tap()
                let i = Self.speeds.firstIndex { $0 >= deck.speed - 0.01 } ?? 0
                deck.speed = Self.speeds[(i + 1) % Self.speeds.count]
            } label: {
                Text(Self.text(deck.speed)).face(.lead, .medium).monospacedDigit().foregroundStyle(deck.speed == 1 ? pal.dim : pal.ink)
                    .contentTransition(.numericText()).animation(Look.quick, value: deck.speed)
                    .frame(minWidth: 56, minHeight: 56, alignment: .trailing)
            }
            .buttonStyle(Press()).accessibilityLabel("Speed \(Self.text(deck.speed))")
        }
    }
    static func text(_ s: Double) -> String { (s == s.rounded() ? String(Int(s)) : String(format: "%g", s)) + "×" }
    private func step(_ icon: String, _ s: Double) -> some View {
        Button {
            Buzz.tap()
            if !app.deck.isOn(reel.key) { app.deck.load(reel) }
            app.deck.skip(s); motor.glide(to: app.deck.now)
        } label: { Image(systemName: icon).font(.system(size: 23, weight: .medium)).foregroundStyle(pal.ink).frame(width: 56, height: 56).contentShape(Rectangle()) }
            .buttonStyle(Press()).accessibilityLabel(s < 0 ? "Back 15 seconds" : "On 15 seconds")
    }
    private func play() {
        Buzz.firm()
        let deck = app.deck
        if !deck.isOn(reel.key) { deck.load(reel, at: motor.value) }
        deck.toggle()
    }
}

/// Round buttons and icons: they give a little under your finger.
struct Press: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? 0.94 : 1).opacity(c.isPressed ? 0.8 : 1).animation(.easeOut(duration: 0.13), value: c.isPressed)
    }
}

extension View {
    /// Hebrew: right to left, whatever the app around it is.
    func hebrew() -> some View { environment(\.layoutDirection, .rightToLeft).multilineTextAlignment(.leading) }
    func sheetLook(_ pal: Palette, _ app: TapeModel) -> some View {
        environment(app).environment(\.pal, pal)
            .foregroundStyle(pal.ink)
            .dynamicTypeSize(Look.sizes)
            .presentationDragIndicator(.visible)
            .presentationBackground(pal == .dark ? Color(white: 0.055) : pal.bg)
            .preferredColorScheme(pal == .dark ? .dark : .light)
    }
}
