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

/// One solid bar you drag under a white knob; what's on it is drawn as blocks. `label` puts a number under some marks, `overlay`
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
    var bars = false                         // a little chart: one bar for every mark
    var handHeight: CGFloat = 58
    var mark: (Double) -> Mark
    var label: (Double) -> String? = { _ in nil }
    var extra: ((inout GraphicsContext, CGSize, (Double) -> CGFloat) -> Void)? = nil
    @Environment(\.pal) private var pal

    var body: some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            let x = { (u: Double) -> CGFloat in handX + CGFloat(u - value) * perUnit }
            let first = max(range.lowerBound, ((value - Double((handX + 20) / perUnit)) / step).rounded(.down) * step)
            let last = min(range.upperBound, value + Double((size.width - handX + 20) / perUnit))
            let mid = base - 9, thick: CGFloat = 14
            if !bars {
                let l = max(-20, x(range.lowerBound) - 7), r = min(size.width + 20, x(range.upperBound) + 7)
                if r > l { ctx.fill(Path(roundedRect: CGRect(x: l, y: mid - thick / 2, width: r - l, height: thick), cornerRadius: thick / 2), with: .color(pal.ink.opacity(0.13))) }
            }
            // neighbours that look the same are one thing (a lesson, a trip): one solid block
            var run: (from: Double, to: Double, m: Mark)? = nil
            func end() {
                guard let r = run else { return }
                run = nil
                if r.to > r.from {
                    let o = (r.m.height >= 40 ? 1 : r.m.height <= 20 ? 0.32 : 0.6) * r.m.opacity
                    ctx.fill(Path(roundedRect: CGRect(x: x(r.from), y: mid - thick / 2, width: max(3, x(r.to + step) - x(r.from) - 2), height: thick), cornerRadius: 5), with: .color(pal.ink.opacity(o)))
                } else {
                    ctx.fill(Path(ellipseIn: CGRect(x: x(r.from) - 2.5, y: mid - 2.5, width: 5, height: 5)), with: .color(pal.ink.opacity(r.m.opacity)))
                }
            }
            var u = (first / step).rounded(.up) * step
            while u <= last + 0.0001 {
                let m = mark(u), px = x(u)
                if bars {
                    let w = max(3, CGFloat(step) * perUnit - 4)
                    ctx.fill(Path(roundedRect: CGRect(x: px - w / 2, y: base - m.height, width: w, height: m.height), cornerRadius: min(4, w / 2)), with: .color(pal.ink.opacity(m.opacity)))
                } else if let r = run, r.m.height == m.height, r.m.opacity == m.opacity { run!.to = u }
                else { end(); if m.height >= 18 { run = (u, u, m) } }
                if let t = label(u) {
                    ctx.draw(Text(t).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(pal.faint), at: CGPoint(x: px, y: base + 18), anchor: .center)
                }
                u += step
            }
            end()
            extra?(&ctx, size, x)
            if hand {
                let k = CGRect(x: handX - 14, y: mid - 14, width: 28, height: 28)
                ctx.fill(Path(ellipseIn: k), with: .color(pal.bg))
                ctx.fill(Path(ellipseIn: k.insetBy(dx: 4, dy: 4)), with: .color(pal.ink))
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
    var coast = true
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
        case .ended: motor.release(coast ? Double(g.velocity(in: g.view).x / perUnit) : 0)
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
    /// `coast`: it runs on a little when you let go. A player or a bar stops exactly at your finger.
    func rulerDrag(_ m: RulerMotor, perUnit: CGFloat, coast: Bool = true) -> some View {
        contentShape(Rectangle()).gesture(SidewaysPan(motor: m, perUnit: perUnit, coast: coast))
    }
}

/// A setting with a number: minus, the number, plus. Keep a finger on it and it runs.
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

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).face(.body).foregroundStyle(pal.ink)
                if let note { Text(note).face(.small).foregroundStyle(pal.faint) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                button("minus", -step)
                Text(text(value)).face(.body, .semibold).monospacedDigit().foregroundStyle(pal.ink)
                    .contentTransition(.numericText(value: Double(value))).frame(minWidth: 54).fixedSize()
                button("plus", step)
            }
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .padding(.vertical, 9).frame(minHeight: 58)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label).accessibilityValue(text(value))
        .accessibilityAdjustableAction { d in move(d == .increment ? step : -step) }
    }

    private func move(_ d: Int) {
        let n = min(max(value + d, range.lowerBound), range.upperBound)
        guard n != value else { return }
        Buzz.tap(); withAnimation(Look.quick) { set(n) }
    }
    private func button(_ icon: String, _ d: Int) -> some View {
        Button { move(d) } label: {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(pal.ink.opacity(d < 0 ? (value > range.lowerBound ? 1 : 0.3) : (value < range.upperBound ? 1 : 0.3)))
                .frame(width: 46, height: 46).contentShape(Rectangle())
        }
        .buttonRepeatBehavior(.enabled)
    }
}
