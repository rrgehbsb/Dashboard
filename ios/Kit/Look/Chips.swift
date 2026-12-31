import SwiftUI

/// A row of big buttons with one chosen (white): trains, buses, days. It brings the chosen one into view by itself.
struct Chips: View {
    struct One: Identifiable, Equatable {
        let id: Int
        let top: String
        var under = ""
    }
    let all: [One]
    let on: Int
    let pick: (Int) -> Void
    @Environment(\.pal) private var pal

    var body: some View {
        ScrollViewReader { r in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(all) { c in
                        Button { Buzz.tap(); withAnimation(Look.quick) { pick(c.id) } } label: {
                            VStack(spacing: 1) {
                                Text(c.top).face(.body, .semibold).monospacedDigit()
                                if !c.under.isEmpty { Text(c.under).face(.small).opacity(0.7) }
                            }
                            .lineLimit(1).fixedSize()
                            .foregroundStyle(c.id == on ? pal.bg : pal.ink)
                            .padding(.horizontal, 20).frame(minHeight: 64)
                            .background(pal.ink.opacity(c.id == on ? 1 : 0.13), in: .capsule)
                        }
                        .buttonStyle(PressRow())
                        .accessibilityAddTraits(c.id == on ? .isSelected : [])
                    }
                }
            }
            .contentMargins(.horizontal, Look.side, for: .scrollContent)
            .scrollIndicators(.hidden)
            .fixedSize(horizontal: false, vertical: true)
            .onAppear { r.scrollTo(on, anchor: on == all.first?.id ? .leading : .center) }
            .onChange(of: on) { _, x in withAnimation(Look.spring) { r.scrollTo(x, anchor: x == all.first?.id ? .leading : .center) } }
        }
    }
}
