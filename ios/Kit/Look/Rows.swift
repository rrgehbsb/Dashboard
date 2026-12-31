import SwiftUI

/// On or off: a line with a dash; on bends it into a check, the same as ticking a to-do.
struct SwitchLine: View {
    let label: String
    var note: String? = nil
    let on: Bool
    let set: (Bool) -> Void
    @Environment(\.pal) private var pal
    var body: some View {
        Button { Buzz.tap(); withAnimation(Look.spring) { set(!on) } } label: {
            HStack(alignment: .top, spacing: 0) {
                TickMark(done: on, size: 18, weight: 2.5, faint: false).opacity(on ? 1 : 0.5).frame(width: 40, height: 22, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    Text(label).face(.body).foregroundStyle(pal.ink)
                    if let note { Text(note).face(.small).foregroundStyle(pal.faint) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12).frame(minHeight: 48)
        }
        .buttonStyle(PressRow())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isToggle).accessibilityValue(on ? "On" : "Off")
    }
}

/// Something you set, and what it's set to.
struct ValueLine: View {
    let label: String
    let value: String
    @Environment(\.pal) private var pal
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label).face(.body).foregroundStyle(pal.ink)
            Spacer(minLength: 0)
            Text(value).face(.body).foregroundStyle(pal.dim).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 12).frame(minHeight: 48).contentShape(Rectangle())
    }
}

/// A part of a longer page: its name in big type, then its lines. Space does the grouping.
struct Part<C: View>: View {
    let title: String
    @ViewBuilder var content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).face(.lead, .semibold).padding(.bottom, 6)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
