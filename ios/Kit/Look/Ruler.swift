import SwiftUI
import UIKit

/// The one control all three apps share: a ruler under a fixed orange hand.
/// Drag it and it clicks past every mark like a real dial, coasts, and settles on a mark.
/// Tick = the time of day, Tape = a lesson, Tank = the weight on the bar and the day's food.
@MainActor @Observable
final class RulerMotor {
    private(set) var value: Double
    /// true from the first touch until you let go and it has settled
    private(set) var moving = false
    @ObservationIgnored var range: ClosedRange<Double>
    @ObservationIgnored var step: Double         // one click
    @ObservationIgnored var bigStep: Double      // a stronger click
    @ObservationIgnored var snap: Double?        // settles on multiples of this
    @ObservationIgnored var stops: [Double]? = nil // …or only on these (real departures)
    @ObservationIgnored var edges: [Double] = [] // extra strong clicks (where something starts)
    @ObservationIgnored var onSettle: ((Double) -> Void)?

    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var velocity: Double = 0     // units per second
    @ObservationIgnored private var target: Double?
    @ObservationIgnored private var grabbed: Double = 0
    @ObservationIgnored private var lastFrame: CFTimeInterval = 0
    @ObservationIgnored private let light = UISelectionFeedbackGenerator()
    @ObservationIgnored private let firm = UIImpactFeedbackGenerator(style: .rigid)
    @ObservationIgnored private var lastClick: CFTimeInterval = 0

    init(_ v: Double, in range: ClosedRange<Double>, step: Double, bigStep: Double, snap: Double? = nil) {
        value = v; self.range = range; self.step = step; self.bigStep = bigStep; self.snap = snap
    }

    /// Set from outside (the clock moving on), without clicks.
    func place(_ v: Double) { if !moving { value = min(max(v, range.lowerBound), range.upperBound) } }

    func grab() {
        stop()
        grabbed = value
        moving = true
        light.prepare(); firm.prepare()
    }
    func drag(_ units: Double) {
        var v = grabbed - units
        // past the end it gets heavy, like everything else on the phone
        if v < range.lowerBound { v = range.lowerBound - rubber(range.lowerBound - v) }
        if v > range.upperBound { v = range.upperBound + rubber(v - range.upperBound) }
        go(v)
    }
    func release(_ unitsPerSecond: Double) {
        velocity = -unitsPerSecond
        // where it would come to rest, then the nearest mark to that
        let rest = value + velocity * 0.325
        var t = min(max(rest, range.lowerBound), range.upperBound)
        if let s = snap { t = min(max((t / s).rounded() * s, range.lowerBound), range.upperBound) }
        if let l = stops, let near = l.min(by: { abs($0 - t) < abs($1 - t) }) { t = near }
        target = t
        run()
    }
    /// Glide to a value (tapping a mark, or back to now).
    func glide(to v: Double, clicks: Bool = false) {
        stop(); moving = true; quiet = !clicks
        velocity = 0
        target = min(max(v, range.lowerBound), range.upperBound)
        run()
    }
    @ObservationIgnored private var quiet = false

    private func rubber(_ x: Double) -> Double { let c = bigStep; return c * (1 - 1 / (x * 0.55 / c + 1)) }

    private func run() {
        link?.invalidate()
        let l = CADisplayLink(target: Proxy { [weak self] l in self?.frame(l) }, selector: #selector(Proxy.tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        lastFrame = 0
        l.add(to: .main, forMode: .common)
        link = l
    }
    private func frame(_ l: CADisplayLink) {
        guard let target else { stop(); return }
        let dt = lastFrame == 0 ? 1.0 / 120 : min(0.1, l.targetTimestamp - lastFrame)
        lastFrame = l.targetTimestamp
        // a critically damped spring that keeps the speed of your finger (worked out exactly,
        // so it feels the same at 60 and 120 frames a second)
        let w = 9.0, x = value - target, k = velocity + w * x, e = exp(-w * dt)
        velocity = (velocity - w * k * dt) * e
        go(target + (x + k * dt) * e)
        if abs(value - target) < step * 0.02, abs(velocity) < step * 0.8 {
            value = target
            stop()
            moving = false; quiet = false
            onSettle?(target)
        }
    }
    private func stop() { link?.invalidate(); link = nil; target = nil; velocity = 0 }

    private func go(_ v: Double) {
        let old = value
        value = v
        guard !quiet, old != v else { return }
        let lo = min(old, v), hi = max(old, v)
        let now = CACurrentMediaTime()
        if edges.contains(where: { $0 > lo && $0 <= hi }) || floor(lo / bigStep) != floor(hi / bigStep) {
            firm.impactOccurred(intensity: 0.75); lastClick = now
        } else if floor(lo / step) != floor(hi / step), now - lastClick > 0.022 {
            light.selectionChanged(); lastClick = now
        }
    }

    private final class Proxy: NSObject {
        let f: @MainActor (CADisplayLink) -> Void
        init(_ f: @escaping @MainActor (CADisplayLink) -> Void) { self.f = f }
        @objc @MainActor func tick(_ l: CADisplayLink) { f(l) }
    }
}

/// How one mark looks.
struct Mark {
    var height: CGFloat
    var opacity: Double
    var width: CGFloat = 2
}

/// Draws the marks around the hand. `label` puts a number under some marks, `overlay`
/// lets each app write on the ruler (lesson names, bus lines).
struct RulerFace: View {
    var value: Double
    var perUnit: CGFloat                     // points for one unit
    var step: Double                         // units between marks
    var range: ClosedRange<Double>
    var handX: CGFloat = Look.side
    var height: CGFloat = 96
    var base: CGFloat = 44                   // marks stand on this line (from the top)
    var hand: Bool = true
    var handHeight: CGFloat = 58
    var handColor: Color = Palette.now
    var mark: (Double) -> Mark
    var label: (Double) -> String? = { _ in nil }
    var extra: ((inout GraphicsContext, CGSize, (Double) -> CGFloat) -> Void)? = nil
    @Environment(\.pal) private var pal

    var body: some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            let x = { (u: Double) -> CGFloat in handX + CGFloat(u - value) * perUnit }
            let first = max(range.lowerBound, ((value - Double((handX + 20) / perUnit)) / step).rounded(.down) * step)
            let last = min(range.upperBound, value + Double((size.width - handX + 20) / perUnit))
            var u = (first / step).rounded(.up) * step
            while u <= last + 0.0001 {
                let m = mark(u), px = x(u)
                let r = CGRect(x: px - m.width / 2, y: base - m.height, width: m.width, height: m.height)
                ctx.fill(Path(roundedRect: r, cornerRadius: m.width / 2), with: .color(pal.ink.opacity(m.opacity)))
                if let t = label(u) {
                    ctx.draw(Text(t).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(pal.faint), at: CGPoint(x: px, y: base + 18), anchor: .center)
                }
                u += step
            }
            extra?(&ctx, size, x)
            if hand {
                let r = CGRect(x: handX - 1.5, y: base - handHeight, width: 3, height: handHeight + 8)
                ctx.fill(Path(roundedRect: r, cornerRadius: 1.5), with: .color(handColor))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Makes a RulerFace draggable. Only sideways drags count, so the page under your thumb
/// still scrolls up and down.
struct SidewaysPan: UIGestureRecognizerRepresentable {
    let motor: RulerMotor
    let perUnit: CGFloat
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Only { Only() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.maximumNumberOfTouches = 1
        g.delegate = context.coordinator
        return g
    }
    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        switch g.state {
        case .began: motor.grab(); motor.drag(Double(g.translation(in: g.view).x / perUnit))
        case .changed: motor.drag(Double(g.translation(in: g.view).x / perUnit))
        case .ended: motor.release(Double(g.velocity(in: g.view).x / perUnit))
        case .cancelled, .failed: motor.release(0)
        default: break
        }
    }
    final class Only: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return true }
            let v = p.velocity(in: p.view)
            return abs(v.x) > abs(v.y)
        }
    }
}
extension View {
    func rulerDrag(_ m: RulerMotor, perUnit: CGFloat) -> some View {
        contentShape(Rectangle()).gesture(SidewaysPan(motor: m, perUnit: perUnit))
    }
}

/// A setting with a number: turn the little ruler instead of tapping plus ten times.
struct RulerField: View {
    let label: String
    var note: String? = nil
    let value: Int
    let range: ClosedRange<Int>
    var step = 1
    var big = 5
    let text: (Int) -> String
    let set: (Int) -> Void
    @Environment(\.pal) private var pal
    @State private var motor = RulerMotor(0, in: 0...1, step: 1, bigStep: 5, snap: 1)
    private let gap: CGFloat = 12

    var body: some View {
        let cur = Int((motor.value / Double(step)).rounded()) * step
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).face(.body).foregroundStyle(pal.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                Text(text(min(max(cur, range.lowerBound), range.upperBound))).face(.body, .semibold).monospacedDigit().foregroundStyle(pal.ink)
            }
            if let note { Text(note).face(.small).foregroundStyle(pal.faint).fixedSize(horizontal: false, vertical: true) }
            GeometryReader { g in
                RulerFace(value: motor.value, perUnit: gap / CGFloat(step), step: Double(step), range: Double(range.lowerBound)...Double(range.upperBound),
                          handX: g.size.width / 2, height: 46, base: 34,
                          handHeight: 28, handColor: motor.moving ? Palette.now : pal.ink, // orange only while you turn it
                          mark: { u in Mark(height: Int(u) % big == 0 ? 20 : 11, opacity: Int(u) % big == 0 ? 0.75 : 0.35) })
                    .rulerDrag(motor, perUnit: gap / CGFloat(step))
            }
            .frame(height: 46)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12), .init(color: .black, location: 0.88), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
        }
        .padding(.vertical, 10)
        .onAppear {
            motor.range = Double(range.lowerBound)...Double(range.upperBound)
            motor.step = Double(step); motor.bigStep = Double(big); motor.snap = Double(step)
            motor.place(Double(value))
            motor.onSettle = { v in let n = Int(v.rounded()); if n != value { set(n) } }
        }
        .onChange(of: value) { _, v in motor.place(Double(v)); motor.onSettle = { x in let n = Int(x.rounded()); if n != v { set(n) } } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label).accessibilityValue(text(value))
        .accessibilityAdjustableAction { d in set(min(max(value + (d == .increment ? step : -step), range.lowerBound), range.upperBound)) }
    }
}
