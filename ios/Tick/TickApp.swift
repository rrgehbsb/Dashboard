import SwiftUI

@main
struct TickApp: App {
    private let app = AppModel.shared
    @Environment(\.scenePhase) private var phase

    // also runs when the iPhone wakes Tick in the background (you left your stop)
    init() {
        let app = AppModel.shared
        RideWatch.shared.begin(app)
        FromWidget.tick = { await app.tickFromWidget($0, $1) }
        FromWidget.add = { app.addOpen = true }
        FromWidget.riding = { await app.rideFromLock() }
        FromWidget.leave = {
            await app.ready()
            let m = Moments.now(app, app.plan(IL.today), sec: IL.nowSec)
            let t = app.plan(IL.today).morning.flatMap { $0.pick.leave > IL.nowMin ? $0 : nil } ?? (1...4).lazy.compactMap { app.morning(IL.add(IL.today, $0)) }.first
            guard let t else { return m.line }
            return "\(t.dk == IL.today ? "Leave" : "\(IL.when(t.dk)), leave") at \(IL.hhmm(t.pick.leave)). \(Moments.busLine(t.pick))"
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
        .backgroundTask(.appRefresh(Snap.task)) { await AppModel.shared.refreshQuietly() }
    }
}
