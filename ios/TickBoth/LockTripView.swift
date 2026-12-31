import SwiftUI
import WidgetKit

/// Marks along a line, for the live rulers on the lock screen (they fill up by themselves:
/// it's the system's own progress bar seen through the marks).
struct MarksShape: Shape {
    var gap: CGFloat = 8
    var width: CGFloat = 2
    var tallEvery = 6
    func path(in r: CGRect) -> Path {
        var p = Path()
        var i = 0
        var x = r.minX
        while x <= r.maxX - width {
            let h = i % tallEvery == 0 ? r.height : r.height * 0.55
            p.addRoundedRect(in: CGRect(x: x, y: r.maxY - h, width: width, height: h), cornerSize: CGSize(width: width / 2, height: width / 2))
            x += gap; i += 1
        }
        return p
    }
}

struct LiveRuler: View {
    let from: Date
    let to: Date
    var height: CGFloat = 18
    var body: some View {
        ZStack {
            MarksShape().fill(.white.opacity(0.24))
            ProgressView(timerInterval: from...max(to, from.addingTimeInterval(1)), countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                .progressViewStyle(.linear).tint(.white)
                .scaleEffect(x: 1, y: 12)
                .frame(height: height)
                .mask(MarksShape())
        }
        .frame(height: height)
    }
}

struct Countdown: View {
    let to: Date
    var size: CGFloat
    var weight: Font.Weight = .medium
    var body: some View {
        Text(timerInterval: min(Date(), to)...to, countsDown: true)
            .font(.system(size: size, weight: weight)).monospacedDigit().tracking(-size * 0.04).lineLimit(1).minimumScaleFactor(0.5)
    }
}

/// The lock-screen card.
struct LockTripView: View {
    let state: TripAttributes.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(state.lead).font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.62))
                    if state.stage == "there" { Text(state.arrive.addingTimeInterval(state.shift), format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute()).font(.system(size: 60, weight: .medium)).monospacedDigit().tracking(-2.4).padding(.leading, -2).padding(.top, -4) }
                    else { Countdown(to: state.target, size: 60).padding(.leading, -2).padding(.top, -4) }
                }
                Spacer(minLength: 8)
                if state.stage == "leave" {
                    Button(intent: OnMyWayIntent()) {
                        Text(state.place == "school" ? "On the bus" : "On my way").font(.system(size: 15, weight: .semibold))
                            .padding(.horizontal, 16).frame(height: 40)
                            .background(.white.opacity(0.16), in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
            LiveRuler(from: state.from, to: state.target).padding(.top, 6)
            HStack(spacing: 0) {
                ForEach(Array((state.steps.prefix(2) + [TripAttributes.Step(at: state.arrive, name: state.place.prefix(1).uppercased() + state.place.dropFirst(), icon: "flag")]).enumerated()), id: \.offset) { i, s in
                    if i > 0 { Spacer(minLength: 10) }
                    (Text(s.at.addingTimeInterval(state.shift), format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute()) + Text("  " + s.name).foregroundStyle(.white.opacity(0.62)))
                        .font(.system(size: 14, weight: .medium)).monospacedDigit().lineLimit(1)
                }
            }
            .padding(.top, 10)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
