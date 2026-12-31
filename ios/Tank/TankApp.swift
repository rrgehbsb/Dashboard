import AppIntents
import SwiftUI
import UserNotifications

@main
struct TankApp: App {
    private let app = TankModel.shared
    private let bell = Bell()
    @Environment(\.scenePhase) private var phase

    // also runs when a button outside the app wakes it (lock screen, widgets, Shortcuts, Siri)
    init() {
        let app = TankModel.shared
        FromTank.done = { app.newDay(); app.done(); await app.flush() }
        FromTank.got = { by in
            guard let s = app.lastSet else { return }
            app.fix(s.lift, s.set, SetVal(w: s.val.w, r: max(0, s.val.r + Double(by))))
            await app.flush()
        }
        FromTank.start = {
            app.newDay()
            guard let n = app.next else { return app.workouts.isEmpty ? "Pick your workouts in Tank first." : "Today’s workout is done." }
            TankLive.show(app, force: true)
            return "\(n.workout.name). First \(n.lift.name.lowercased())\(n.w.map { ", \(Gym.num($0)) \(n.lift.unit)" } ?? "")."
        }
        FromTank.eat = { text in
            guard app.signedIn || app.demo else { return "Open Tank and sign in first." }
            let was = app.eaten(IL.today).kcal
            await app.eat(text)
            await app.flush()
            let now = app.eaten(IL.today).kcal, k = Int((now - was).rounded())
            guard k > 0 else { return "Saved, but I couldn’t tell the calories." }
            return app.goal.kcal.map { $0 > Int(now) ? "\(k) calories. \((Double($0) - now).formatted(.number.precision(.fractionLength(0)))) to go." : "\(k) calories. The tank is full." } ?? "\(k) calories."
        }
        FromTank.again = { id in
            if let b = app.usual(8).first(where: { $0.id == id }) { app.eatAgain(b) }
            TankSnap.write(app)
            await app.flush()
        }
        FromTank.open = { app.eatOpen = true }
        UNUserNotificationCenter.current().delegate = bell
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

/// With Tank open, the end of the rest is only a sound (the page already shows it).
private final class Bell: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.sound] }
}

/// What Siri, Spotlight and Shortcuts know without any setup.
struct TankShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: EatIntent(), phrases: ["Log food with \(.applicationName)", "Fill \(.applicationName)", "I ate something, \(.applicationName)"], shortTitle: "Log food", systemImageName: "fork.knife")
        AppShortcut(intent: StartGymIntent(), phrases: ["Start my workout with \(.applicationName)", "Start \(.applicationName)"], shortTitle: "Start my workout", systemImageName: "dumbbell")
    }
}
