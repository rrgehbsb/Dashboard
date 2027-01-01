import AppIntents
import BackgroundTasks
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
            if app.deck.playing { app.deck.pause(); return "Paused." }
            app.deck.load(r); app.deck.play()
            return "\(IL.when(dk)) in \(max(1, Int((r.length / 60).rounded()))) minutes."
        }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: TapeModel.later, using: .main) { t in
            let job = Task { @MainActor in await app.catchUp(); t.setTaskCompleted(success: !Task.isCancelled) }
            t.expirationHandler = { job.cancel() }
        }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: TapeModel.night, using: .main) { t in
            Task { @MainActor in await app.nightListen(); t.setTaskCompleted(success: true) }
            t.expirationHandler = { Task { @MainActor in app.hush() } }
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
        // Words come as they're said while Tape is open, whatever page is in front. (It can't hang on the
        // recorder's own onAppear: the round button is a tab, so its page "disappears" right after it shows.)
        .onChange(of: phase, initial: true) { _, p in app.rec.look(p != .background) }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await app.wake() } }
            if p == .background { app.sleep(); app.planLater() }
        }
    }
}

/// What Siri, Spotlight and Shortcuts know without any setup.
struct TapeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: RecordDayIntent(), phrases: ["Record school with \(.applicationName)", "Start \(.applicationName)"], shortTitle: "Record school", systemImageName: "mic")
        AppShortcut(intent: RecordLessonIntent(), phrases: ["Record this lesson with \(.applicationName)"], shortTitle: "This lesson", systemImageName: "waveform")
        AppShortcut(intent: PlayDayIntent(), phrases: ["Play my lessons in \(.applicationName)", "Play \(.applicationName)"], shortTitle: "Play my lessons", systemImageName: "play")
        AppShortcut(intent: StopTapeIntent(), phrases: ["Stop \(.applicationName)"], shortTitle: "Stop", systemImageName: "stop")
    }
}
