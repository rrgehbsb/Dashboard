import SwiftUI

@main
struct TickApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var phase

    init() { Fonts.register() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(\.pal, app.light ? .light : .dark)
                .preferredColorScheme(app.light ? .light : .dark)
                .tint(Palette.accent)
        }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await app.wake() } }
            if p == .background { app.sleep() }
        }
    }
}
