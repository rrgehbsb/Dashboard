import AppIntents
import SwiftUI
import WidgetKit

/// A plain bar on the lock screen that fills up by itself until the bell.
struct TapeBar: View {
    let from: Date
    let to: Date
    var height: CGFloat = 8
    var body: some View {
        ZStack {
            Capsule().fill(.white.opacity(0.18))
            ProgressView(timerInterval: from...max(to, from.addingTimeInterval(1)), countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                .progressViewStyle(.linear).tint(.white).scaleEffect(x: 1, y: 14).frame(height: height).mask(Capsule())
        }
        .frame(height: height)
    }
}

/// The lock-screen card while Tape records, waits for the next lesson, or offers to start.
struct LockTapeView: View {
    let s: TapeAttributes.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(lead).font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.62)).lineLimit(1).minimumScaleFactor(0.7)
                    number.font(.system(size: 60, weight: .semibold)).monospacedDigit().tracking(-2.4).lineLimit(1).minimumScaleFactor(0.5).padding(.leading, -2).padding(.top, -4)
                }
                Spacer(minLength: 8)
                button
            }
            if let to = s.to { TapeBar(from: s.mode == .waiting ? Date() : s.from, to: to).padding(.top, 6) }
            HStack(spacing: 0) {
                Text(foot).foregroundStyle(.white.opacity(0.62)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 10)
                if s.marks > 0 { Text(s.marks == 1 ? "1 marked" : "\(s.marks) marked") }
            }
            .font(.system(size: 14, weight: .medium)).monospacedDigit().padding(.top, 10)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    var lead: String {
        switch s.mode {
        case .on: s.name == "Lesson" ? "Taping" : "Taping \(s.name)"
        case .waiting: "\(s.name) in"
        case .paused: "Paused by a call"
        case .ready: "\(s.name) in"
        }
    }
    @ViewBuilder var number: some View {
        switch s.mode {
        case .on: Text(timerInterval: s.from...s.from.addingTimeInterval(8 * 3600), countsDown: false)
        case .paused: Text("II")
        case .waiting, .ready: Text(timerInterval: min(Date(), s.to ?? Date())...(s.to ?? Date()), countsDown: true)
        }
    }
    @ViewBuilder var button: some View {
        switch s.mode {
        case .on: pill("On the test", MarkIntent(), main: true)
        case .ready: pill("Record the day", RecordDayIntent(), main: true)
        default: EmptyView()
        }
    }
    private func pill(_ t: String, _ i: some AppIntent, main: Bool = false) -> some View {
        Button(intent: i) {
            Text(t).font(.system(size: 15, weight: .semibold)).padding(.horizontal, 16).frame(height: 40)
                .foregroundStyle(main ? .black : .white).background(main ? .white : .white.opacity(0.16), in: .capsule)
        }
        .buttonStyle(.plain)
    }
    private var foot: String {
        switch s.mode {
        case .on: s.next ?? "The last one today"
        case .waiting: "The break isn’t taped"
        case .paused: "It goes on after the call"
        case .ready: "Every lesson, without the breaks"
        }
    }
}
