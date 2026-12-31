import SwiftUI
import UIKit

/// A check inside a circle.
struct CheckShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.27, y: r.minY + r.height * 0.53))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.44, y: r.minY + r.height * 0.69))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.74, y: r.minY + r.height * 0.34))
        return p
    }
}

/// The round tick of all three apps: a dark button that fills with white, then the check is drawn.
struct TickMark: View {
    var done: Bool
    var size: CGFloat = 24
    var weight: CGFloat = 3
    var faint = true
    @Environment(\.pal) private var pal
    var body: some View {
        let d = max(24, size + 5)
        ZStack {
            Circle().fill(LinearGradient(colors: [pal.ink.opacity(0.20), pal.ink.opacity(0.11)], startPoint: .top, endPoint: .bottom))
            Circle().strokeBorder(LinearGradient(colors: [pal.ink.opacity(0.26), pal.ink.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            Circle().fill(pal.ink).scaleEffect(done ? 1 : 0.001).animation(.spring(duration: 0.32, bounce: 0.35), value: done)
            CheckShape().trim(from: 0, to: done ? 1 : 0)
                .stroke(pal.bg, style: StrokeStyle(lineWidth: d * 0.105, lineCap: .round, lineJoin: .round))
                .animation(done ? .easeOut(duration: 0.22).delay(0.08) : .easeOut(duration: 0.08), value: done)
        }
        .frame(width: d, height: d)
    }
}

enum Buzz {
    @MainActor static func done() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    @MainActor static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    @MainActor static func firm() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
}
