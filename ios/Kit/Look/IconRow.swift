import SwiftUI

/// The row all three apps are made of: a round picture, what it is, a quieter line, and a value on the right.
struct IconRow: View {
    let icon: String, name: String
    var note = ""
    var value = ""
    var big = true                           // the value is a time or a number, so it's as loud as the name
    @Environment(\.pal) private var pal
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(pal.ink)
                .frame(width: 46, height: 46).background(pal.ink.opacity(0.13), in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).face(.body, .semibold).fixedSize(horizontal: false, vertical: true)
                if !note.isEmpty { Text(note).face(.small).foregroundStyle(pal.dim).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            if !value.isEmpty {
                Text(value).face(big ? .lead : .small, big ? .semibold : .regular).monospacedDigit().foregroundStyle(big ? pal.ink : pal.dim).fixedSize()
            }
        }
        .foregroundStyle(pal.ink).multilineTextAlignment(.leading)
        .frame(minHeight: 62)
        .accessibilityElement(children: .combine)
    }
}

/// Sound as solid bars around the middle, the newest on the right.
struct Voice: View {
    /// How loud, 0 to 1, oldest first.
    let bars: [CGFloat]
    var shift: CGFloat = 0                   // 0 to 1: how far the next bar has come in
    var loud = false
    @Environment(\.pal) private var pal
    static let step: CGFloat = 9
    var body: some View {
        Canvas { ctx, size in
            for (i, b) in bars.enumerated() {
                let x = size.width - Self.step * (CGFloat(bars.count - 1 - i) + shift) - 5
                guard x > -5 else { continue }
                let h = max(5, b * size.height * (loud ? 1 : 0.9))
                ctx.fill(Path(roundedRect: CGRect(x: x - 2.5, y: (size.height - h) / 2, width: 5, height: h), cornerRadius: 2.5), with: .color(pal.ink.opacity(loud ? 1 : 0.25 + 0.75 * Double(x / size.width))))
            }
        }
        .accessibilityHidden(true)
    }
}
