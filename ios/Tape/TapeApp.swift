import SwiftUI

@main
struct TapeApp: App {
    private let app = TapeModel.shared
    @Environment(\.scenePhase) private var phase

    // also runs when a button outside the app wakes it (lock screen, Shortcuts, Siri)
    init() {
        let app = TapeModel.shared
        FromTape.record = { day in await app.rec.start(day: day, app) }
        FromTape.stop = { app.rec.stop() }
        FromTape.mark = { app.rec.mark() }
        FromTape.play = {
            guard let dk = app.tapes.lastDay else { return "No lessons on tape yet." }
            let r = app.reel(day: dk)
            guard r.length > 0 else { return "No lessons on tape yet." }
            app.deck.load(r); app.deck.play()
            return "\(IL.when(dk)) in \(max(1, Int((r.length / 60).rounded()))) minutes."
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(\.pal, app.light ? .light : .dark)
                .dynamicTypeSize(Look.sizes)
                .preferredColorScheme(app.light ? .light : .dark)
                .tint(app.light ? .black : .white)
        }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await app.wake() } }
            if p == .background { app.sleep() }
        }
    }
}
