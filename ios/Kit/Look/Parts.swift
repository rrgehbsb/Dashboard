import SwiftUI

/// The big number: counts down with rolling digits. Under an hour it's minutes and
/// seconds; over an hour the seconds go small beside it, like a stopwatch.
struct BigCount: View {
    var seconds: Double
    var size: CGFloat = 128
    @Environment(\.pal) private var pal
    var body: some View {
        let s = max(0, Int(seconds.rounded(.down)))
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(s >= 3600 ? String(format: "%d:%02d", s / 3600, (s % 3600) / 60) : String(format: "%d:%02d", s / 60, s % 60))
                .face(.number(size))
            if s >= 3600 {
                Text(String(format: "%02d", s % 60)).face(.number(size * 0.3)).foregroundStyle(pal.faint)
            }
        }
        .contentTransition(.numericText(countsDown: true))
        .animation(.snappy(duration: 0.3), value: s)
        .lineLimit(1).minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Duration.seconds(s >= 600 ? s / 60 * 60 : s).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))
    }
}

/// White and wide: the one main button of a screen.
struct MainButton: ButtonStyle {
    @Environment(\.pal) private var pal
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.face(.body, .semibold)
            .foregroundStyle(pal.bg)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(pal.ink.opacity(on ? 1 : 0.3), in: .capsule)
            .scaleEffect(c.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.14), value: c.isPressed)
    }
}

/// Rows and plain words that can be tapped: they dip a little under your finger.
struct PressRow: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.contentShape(Rectangle())
            .opacity(c.isPressed ? 0.55 : 1)
            .scaleEffect(c.isPressed ? 0.985 : 1, anchor: .leading)
            .animation(.easeOut(duration: 0.12), value: c.isPressed)
    }
}

extension TabRole {
    /// The round button beside the bar (iOS 27 has a name for it, 26 lends the search one).
    static var round: TabRole { if #available(iOS 27.0, *) { .prominent } else { .search } }
}

/// "Done: …   Undo", floating glass at the bottom.
struct UndoBar: View {
    let text: String
    let undo: () -> Void
    @Environment(\.pal) private var pal
    var body: some View {
        HStack(spacing: 16) {
            Text(text).face(.small, .medium).foregroundStyle(pal.ink).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Undo", action: undo).face(.small, .semibold).foregroundStyle(pal.ink).frame(minWidth: 52, minHeight: 44)
        }
        .padding(.leading, 20).padding(.trailing, 10).frame(minHeight: 52)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.horizontal, 16)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
