import AVFoundation
import SwiftUI

struct RootView: View {
    @Environment(TapeModel.self) private var app
    @State private var setup = false
    var body: some View {
        Group {
            if !(app.signedIn || app.demo) { SignInView(app: "Tape", line: "Your lessons, in ten minutes.") { try await app.signIn(email: $0, password: $1) } create: { try await app.signUp(name: $0, email: $1, password: $2) } }
            else if setup { TapeSetup { asked = true; withAnimation(Look.spring) { setup = false } } }
            else { MainView() }
        }
        .task { await app.wake() }
        .onChange(of: app.fresh, initial: true) { _, f in
            guard f, !asked else { return }
            setup = app.demo ? UserDefaults.standard.bool(forKey: "demoNew") : app.schoolSettings.cls == nil || AVAudioApplication.shared.recordPermission == .undetermined
        }
        .onOpenURL { u in
            if u.isFileURL { Task { await app.add(u); if u.path.contains("/Inbox/") { try? FileManager.default.removeItem(at: u) } } }
            else if u.host() == "record" { Task { await app.rec.start(day: true, app) } }
            else if u.host() == "stop" { app.rec.stop() }
        }
    }
    private var asked: Bool {
        get { UserDefaults.standard.bool(forKey: "tape.asked") && !app.demo }
        nonmutating set { if !app.demo { UserDefaults.standard.set(newValue, forKey: "tape.asked") } }
    }
}

enum Spot: Hashable { case day, subjects, record }

struct MainView: View {
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var spot: Spot = UserDefaults.standard.string(forKey: "tab") == "subjects" ? .subjects : .day
    @State private var dayPath = NavigationPath()
    @State private var subPath = NavigationPath()

    var body: some View {
        @Bindable var app = app
        // the round button isn't a page: it starts taping, from wherever you are
        let pick = Binding(get: { spot }, set: { s in if s == .record { record() } else { if s == spot { if s == .day { dayPath = .init() } else { subPath = .init() } }; spot = s } })
        TabView(selection: pick) {
            Tab("Lessons", systemImage: "waveform", value: Spot.day) { stack($dayPath) { DayView() } }
            Tab("Subjects", systemImage: "books.vertical", value: Spot.subjects) { stack($subPath) { SubjectsView() } }
            Tab(app.rec.running ? "Taping" : "Record", systemImage: app.rec.running ? "record.circle" : "mic", value: Spot.record, role: .round) { Color.clear }
        }
        .tint(pal.ink)
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(Mini { go($0) })
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if let u = app.undo { UndoBar(text: u.text) { withAnimation(Look.quick) { app.runUndo() } }.id(u.id) }
                else if let p = app.adding { Note(text: "Writing down your recording, \(Int(p * 100))%") }
                else if let t = app.rec.trouble { Note(text: t).onTapGesture { app.rec.trouble = nil } }
            }
            .padding(.bottom, app.deck.playing && app.here != app.deck.reel?.key ? 122 : 62)
        }
        .animation(Look.quick, value: app.undo?.id)
        .task { await test() }
    }

    private func stack<V: View>(_ path: Binding<NavigationPath>, @ViewBuilder _ v: () -> V) -> some View {
        NavigationStack(path: path) {
            ZStack { pal.bg.ignoresSafeArea(); v() }
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: String.self) { LessonView(id: $0) }
                .navigationDestination(for: Moment.self) { LessonView(id: $0.lesson, from: $0.t) }
                .navigationDestination(for: SubjectPage.self) { SubjectView(name: $0.name) }
        }
    }

    /// The small player takes you to what it's playing.
    private func go(_ r: Reel) {
        let p = r.key.split(separator: ":", maxSplits: 1).map(String.init)
        guard p.count == 2 else { return }
        switch p[0] {
        case "subject": spot = .subjects; subPath = .init(); subPath.append(SubjectPage(name: p[1]))
        case "day": spot = .day; dayPath = .init()
        default: spot = .day; dayPath = .init(); dayPath.append(p[1])
        }
    }

    private func record() {
        Buzz.firm()
        dayPath = .init()
        withAnimation(Look.quick) { spot = .day }
        guard !app.rec.running else { return }
        let left = app.slots(IL.today).contains { $0.end > IL.nowMin && $0.start < IL.nowMin + 180 }
        app.deck.pause()
        Task { await app.rec.start(day: left, app) }
    }

    /// Launch arguments for testing: -open lesson|subject, -play YES, -startDay YES
    private func test() async {
        guard app.demo || Supa.pretend != nil else { return }
        let d = UserDefaults.standard
        try? await Task.sleep(nanoseconds: 600_000_000)
        if d.bool(forKey: "startDay") { await app.rec.start(day: true, app) }
        if d.string(forKey: "page") == "you" { app.youOpen = true }
        let i = d.integer(forKey: "n"), l = app.tapes.on(app.tapes.lastDay ?? "")[safe: i]
        if d.string(forKey: "open") == "lesson", let l { dayPath.append(l.id) }
        if d.string(forKey: "open") == "subject" { spot = .subjects; subPath.append(SubjectPage(name: Sample.physics)) }
        if d.bool(forKey: "play"), let l {
            try? await Task.sleep(nanoseconds: 500_000_000)
            let whole = d.bool(forKey: "whole")
            let r = d.string(forKey: "open") == "lesson" ? app.reel(l, whole: whole) : app.reel(day: l.dk)
            app.deck.load(r, at: d.double(forKey: "at")); app.deck.play()
        }
    }
}

/// Something's playing that isn't on this page: a small player over the bar.
private struct Mini: ViewModifier {
    let go: (Reel) -> Void
    @Environment(TapeModel.self) private var app
    @State private var held = false // paused right here
    func body(content: Content) -> some View {
        let deck = app.deck
        if #available(iOS 26.1, *) {
            content
                .tabViewBottomAccessory(isEnabled: deck.reel != nil && deck.reel?.key != app.here && (deck.playing || held) && !app.rec.running) { player }
                .onChange(of: app.here) { held = false }
        } else { content }
    }
    private var player: some View {
        let deck = app.deck
        return HStack(spacing: 0) {
            Button { if let r = deck.reel { Buzz.tap(); go(r) } } label: {
                HStack(spacing: 10) {
                    Text(deck.id.flatMap { app.tapes.all[$0]?.name } ?? "").face(.body, .medium).lineLimit(1)
                    Spacer(minLength: 0)
                    TimelineView(.periodic(from: .now, by: 0.5)) { _ in Text(IL.clock(max(0, (deck.reel?.length ?? 0) - deck.now))).face(.body).monospacedDigit().foregroundStyle(.secondary) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { Buzz.tap(); held = deck.playing; deck.toggle() } label: {
                Image(systemName: deck.playing ? "pause.fill" : "play.fill").font(.system(size: 19, weight: .bold)).contentTransition(.symbolEffect(.replace)).frame(width: 52, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(deck.playing ? "Pause" : "Play")
        }
        .padding(.leading, 20).padding(.trailing, 4)
    }
}

/// A line of news over the bar.
private struct Note: View {
    let text: String
    @Environment(\.pal) private var pal
    var body: some View {
        Text(text).face(.small, .medium).foregroundStyle(pal.ink).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 20).padding(.vertical, 14).glassEffect(.regular, in: .capsule).padding(.horizontal, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
