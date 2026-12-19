import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct TickWidgetBundle: WidgetBundle {
    init() { Fonts.register() }
    var body: some Widget {
        TripLiveActivity()
    }
}

/// Lock screen + Dynamic Island: "Leave in 4:12" counting down by itself.
struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripAttributes.self) { context in
            LockTripView(state: context.state)
                .activityBackgroundTint(Color(hex: 0x0E0E10))
                .activitySystemActionForegroundColor(Palette.accent)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(s.stage == "leave" ? "Leave in" : "\(s.place.capitalized) in")
                        .font(.geist(15, .medium)).foregroundStyle(.secondary)
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: Date()...max(Date(), s.target), countsDown: true)
                        .font(.mono(22, .semibold)).foregroundStyle(Palette.accent)
                        .multilineTextAlignment(.trailing).monospacedDigit()
                        .frame(maxWidth: 110, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.headline).font(.geist(16, .semibold))
                        Text(s.detail).font(.geist(14)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                Image(systemName: s.stage == "leave" ? "figure.walk" : "bus.fill")
                    .foregroundStyle(Palette.accent)
            } compactTrailing: {
                Text(timerInterval: Date()...max(Date(), s.target), countsDown: true)
                    .font(.mono(14, .semibold)).monospacedDigit()
                    .frame(maxWidth: 52)
                    .foregroundStyle(Palette.accent)
            } minimal: {
                Image(systemName: "checkmark").foregroundStyle(Palette.accent)
            }
        }
    }
}

