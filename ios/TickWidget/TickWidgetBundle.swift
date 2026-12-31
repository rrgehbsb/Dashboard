import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct TickWidgetBundle: WidgetBundle {
    var body: some Widget {
        TripLiveActivity()
    }
}

/// Lock screen + Dynamic Island: the trip, counting down by itself.
struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripAttributes.self) { context in
            LockTripView(state: context.state)
                .activityBackgroundTint(.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(s.lead).font(.system(size: 17, weight: .medium)).foregroundStyle(.secondary).padding(.leading, 8).padding(.top, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: Date()...max(Date(), s.target), countsDown: true)
                        .font(.system(size: 34, weight: .medium)).monospacedDigit().tracking(-1)
                        .multilineTextAlignment(.trailing).frame(maxWidth: 130, alignment: .trailing).padding(.trailing, 8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        LiveRuler(from: s.from, to: s.target, height: 14)
                        if let n = s.steps.first {
                            Text("\(n.name) at \(n.at, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute()), \(s.place) at \(s.arrive, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute())")
                                .font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 4)
                }
            } compactLeading: {
                Image(systemName: s.stage == "leave" ? "figure.walk" : s.steps.first?.icon ?? "figure.walk").font(.system(size: 14, weight: .semibold))
            } compactTrailing: {
                Text(timerInterval: Date()...max(Date(), s.target), countsDown: true)
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit().multilineTextAlignment(.trailing).frame(maxWidth: 54)
            } minimal: {
                Text(timerInterval: Date()...max(Date(), s.target), countsDown: true).font(.system(size: 11, weight: .semibold)).monospacedDigit()
            }
            .keylineTint(.orange)
        }
    }
}
