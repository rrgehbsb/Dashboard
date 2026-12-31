import SwiftUI
import UIKit

/// The dash in front of a list line, like you'd write it by hand (and like a mark on a ruler).
/// Tap it and it bends into a check.
struct TickShape: Shape {
    var t: CGFloat // 0 = a dash, 1 = a check
    var animatableData: CGFloat { get { t } set { t = newValue } }
    func path(in r: CGRect) -> Path {
        func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: r.minX + (a.x + (b.x - a.x) * t) * r.width, y: r.minY + (a.y + (b.y - a.y) * t) * r.height) }
        var p = Path()
        p.move(to: mix(CGPoint(x: 0.1, y: 0.5), CGPoint(x: 0.04, y: 0.56)))
        p.addLine(to: mix(CGPoint(x: 0.42, y: 0.5), CGPoint(x: 0.36, y: 0.88)))
        p.addLine(to: mix(CGPoint(x: 0.9, y: 0.5), CGPoint(x: 0.98, y: 0.1)))
        return p
    }
}

struct TickMark: View {
    var done: Bool
    var size: CGFloat = 24
    var weight: CGFloat = 3
    var faint = true
    /// The check is drawn in orange (it's happening now), then turns white like the rest.
    @State private var hot = false
    @Environment(\.pal) private var pal
    var body: some View {
        TickShape(t: done ? 1 : 0)
            .stroke(hot ? Palette.now : done && faint ? pal.faint : pal.ink, style: StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .animation(.spring(duration: 0.38, bounce: 0.32), value: done)
            .onChange(of: done) { _, d in
                hot = d
                if d { withAnimation(.easeOut(duration: 0.5).delay(0.7)) { hot = false } }
            }
    }
}

enum Buzz {
    @MainActor static func done() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    @MainActor static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    @MainActor static func firm() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
}
