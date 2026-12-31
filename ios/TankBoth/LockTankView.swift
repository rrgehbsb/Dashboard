import AppIntents
import SwiftUI
import WidgetKit

/// The rest as ruler marks that fill up by themselves.
struct RestBar: View {
    let from: Date
    let until: Date
    var height: CGFloat = 18
    private struct Marks: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            let n = Int(r.width / 6), step = r.width / CGFloat(max(1, n))
            for i in 0...n {
                let h = r.height * (i % 6 == 0 ? 1 : 0.5)
                p.addRoundedRect(in: CGRect(x: r.minX + min(CGFloat(i) * step, r.width - 2), y: r.maxY - h, width: 2, height: h), cornerSize: CGSize(width: 1, height: 1))
            }
            return p
        }
    }
    var body: some View {
        ZStack {
            Marks().fill(.white.opacity(0.24))
            ProgressView(timerInterval: from...max(until, from.addingTimeInterval(1)), countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                .progressViewStyle(.linear).tint(.white).scaleEffect(x: 1, y: 14).frame(height: height).mask(Marks())
        }
        .frame(height: height)
    }
}

/// The lock-screen card for a whole workout: the phone can stay locked, one button does it all.
struct LockTankView: View {
    let s: TankAttributes.ContentState
    /// The rest ran out while the app was asleep: show the set instead.
    var over = false
    private var resting: Bool { s.mode == .rest && !over }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(lead).font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.62)).lineLimit(1).minimumScaleFactor(0.7)
                    number(60).padding(.top, -4)
                }
                Spacer(minLength: 4)
                tick
            }
            if resting, let a = s.from, let b = s.until { RestBar(from: a, until: b).padding(.top, 6) }
            foot.padding(.top, resting ? 8 : 6)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var lead: String { resting ? "\(s.lift) in" : s.lift }
    @ViewBuilder func number(_ size: CGFloat) -> some View {
        if resting, let b = s.until {
            Text(timerInterval: min(Date(), b)...b, countsDown: true).font(.system(size: size, weight: .medium)).monospacedDigit().tracking(-size * 0.04).lineLimit(1).minimumScaleFactor(0.5).padding(.leading, -2)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(s.big).font(.system(size: size, weight: .medium)).monospacedDigit().tracking(-size * 0.04).lineLimit(1).padding(.leading, -2)
                Text(s.unit).font(.system(size: max(13, size * 0.3), weight: .medium)).foregroundStyle(.white.opacity(0.46)).lineLimit(1)
            }
            .minimumScaleFactor(0.5)
        }
    }
    @ViewBuilder var tick: some View {
        if s.mode != .done {
            Button(intent: SetDoneIntent()) {
                Text("Done").font(.system(size: 17, weight: .semibold)).padding(.horizontal, 20).frame(height: 48)
                    .foregroundStyle(.black).background(.white, in: .capsule)
            }
            .buttonStyle(.plain).accessibilityHint("Writes down this set and starts the rest")
        }
    }
    @ViewBuilder private var foot: some View {
        HStack(spacing: 0) {
            Text(resting ? "\(s.big) \(s.unit)\(s.todo.isEmpty ? "" : ", \(s.todo)")" : s.mode == .done ? s.todo : [s.todo, s.count].filter { !$0.isEmpty }.joined(separator: ", "))
                .foregroundStyle(.white.opacity(0.62)).lineLimit(s.mode == .done ? 2 : 1).minimumScaleFactor(0.8)
            Spacer(minLength: 10)
            if resting, let g = s.got {
                step("minus", -1, "One rep less")
                Text("Got \(g)").frame(minWidth: 52)
                step("plus", 1, "One rep more")
            }
        }
        .font(.system(size: 15, weight: .medium)).monospacedDigit()
    }
    private func step(_ icon: String, _ by: Int, _ label: String) -> some View {
        Button(intent: GotIntent(by)) {
            Image(systemName: icon).font(.system(size: 13, weight: .bold)).frame(width: 34, height: 30).background(.white.opacity(0.16), in: .capsule).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}
