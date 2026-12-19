import AppIntents
import SwiftUI

/// The lock-screen card (used by the Live Activity, and by the app to preview it).
struct LockTripView: View {
    let state: TripAttributes.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.stage == "leave" ? "Leave in" : "\(state.place.capitalized) in")
                    .font(.syne(22))
                Spacer()
                Text(state.headline).font(.geist(15, .semibold)).foregroundStyle(Color(hex: 0xA8A8AD))
            }
            Text(timerInterval: Date()...max(Date(), state.target), countsDown: true)
                .font(.syne(46)).monospacedDigit()
                .foregroundStyle(Palette.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(alignment: .firstTextBaseline) {
                Text(state.detail).font(.geist(14)).foregroundStyle(Color(hex: 0xA8A8AD))
                Spacer(minLength: 8)
                if state.stage == "leave" {
                    Button(intent: OnMyWayIntent()) {
                        Text("On my way →")
                            .font(.syne(16))
                            .padding(.bottom, 4)
                            .overlay(alignment: .bottom) { Rectangle().fill(Palette.accent).frame(height: 3) }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .foregroundStyle(Color(hex: 0xF4F4F5))
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
