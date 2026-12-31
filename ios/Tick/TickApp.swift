import SwiftUI

@main
struct TickApp: App {
    private let app = AppModel.shared
    @Environment(\.scenePhase) private var phase

    // also runs when the iPhone wakes Tick in the background (you left your stop)
    init() { RideWatch.shared.begin(AppModel.shared) }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(\.pal, app.light ? .light : .dark)
                .preferredColorScheme(app.light ? .light : .dark)
                .tint(app.light ? .black : .white)
        }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await app.wake() } }
            if p == .background { app.sleep() }
        }
    }
}
