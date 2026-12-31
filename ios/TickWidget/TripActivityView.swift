import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Lock screen + Dynamic Island: the trip, counting down by itself.
struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripAttributes.self) { context in
            // nobody touched it and the leaving time passed: it moves on to the next step
            LockTripView(state: context.isStale ? context.state.passed : context.state)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.isStale ? context.state.passed : context.state, icon = s.stage == "there" ? "checkmark" : s.stage == "leave" ? "figure.walk" : s.steps.first?.icon ?? "figure.walk"
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.lead).font(.system(size: 17, weight: .semibold))
                        if let n = s.steps.first(where: { $0.at > s.target }) ?? s.steps.first {
                            Text("\(n.name) \(n.at.addingTimeInterval(s.shift), format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute())").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.62)).monospacedDigit()
                        }
                    }
                    .padding(.leading, 8).padding(.top, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if s.stage != "there" { Countdown(to: s.target, size: 44).multilineTextAlignment(.trailing).frame(maxWidth: 140, alignment: .trailing).padding(.trailing, 8) }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    LiveRuler(from: s.from, to: s.target, height: 20).padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 6)
                }
            } compactLeading: {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold))
            } compactTrailing: {
                if s.stage != "there" { Countdown(to: s.target, size: 15, weight: .semibold).multilineTextAlignment(.trailing).frame(maxWidth: 48) }
            } minimal: {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold))
            }
            .keylineTint(.orange)
        }
    }
}
