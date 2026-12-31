import SwiftUI

/// The first open: four questions, one at a time, then it plans your day.
struct SetupFlow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    enum Step: Int { case cls = 1, groups, stop, late }
    @State private var step: Step = .cls
    @State private var waiting = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            pal.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // four marks, the hand on the question you're at
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(1..<5) { i in
                            Capsule().fill(i == step.rawValue ? Palette.now : pal.ink.opacity(i < step.rawValue ? 0.9 : 0.25)).frame(width: 3, height: i == step.rawValue ? 28 : 16)
                        }
                    }
                    .frame(height: 28, alignment: .bottom).accessibilityLabel("Question \(step.rawValue) of 4")
                    Text(title).face(.title).padding(.top, 26).fixedSize(horizontal: false, vertical: true)
                    Text(note).face(.body).foregroundStyle(pal.dim).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
                    Group {
                        switch step {
                        case .cls:
                            ClassGrid(app: app) { wait($0) }.allowsHitTesting(!waiting)
                            if waiting { ProgressView().tint(pal.dim).frame(minHeight: 56) } else { Button("I’m not at this school") { app.skipSetup(); app.setupOpen = false }.face(.body).foregroundStyle(pal.faint).frame(minHeight: 56) }
                        case .groups:
                            GroupTicks(app: app)
                        case .stop:
                            StopSearch { go(.late) }
                            Button("I don’t take the bus") { var c = app.commute; c.setup = true; app.setCommute(c); go(.late) }.face(.body).foregroundStyle(pal.faint).frame(minHeight: 56)
                        case .late:
                            let s = app.schoolSettings
                            RulerField(label: "Late by up to", value: s.lateMin, range: 0...30, step: 5, big: 15, text: { $0 == 0 ? "never" : "\($0) min" }) { v in var n = s; n.lateMin = v; app.setSchoolSettings(n) }
                            if s.lateMin > 0 { SwitchLine(label: "Only on 07:45 days", on: !s.lateAll) { v in var n = s; n.lateAll = !v; app.setSchoolSettings(n) } }
                            Button("Show me my day", action: finish).buttonStyle(MainButton()).padding(.top, 30)
                        }
                    }
                    .padding(.top, 22)
                }
                .padding(.horizontal, Look.side).padding(.top, 30).padding(.bottom, 40)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(step)
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .safeAreaBar(edge: .bottom) {
                // the list of groups is long: its button stays in reach
                if step == .groups {
                    Button(app.schoolSettings.mine.isEmpty ? "None of these" : "Next") { go(.stop) }
                        .buttonStyle(MainButton()).padding(.horizontal, Look.side).padding(.vertical, 8)
                        .transition(.opacity)
                }
            }
        }
        .foregroundStyle(pal.ink)
        .task {
            if app.schoolSettings.cls != nil { step = app.commute.stop == nil ? .stop : .late }
            // for testing: -demoNew YES -setupStep groups|stop|late
            if app.demo, let t = UserDefaults.standard.string(forKey: "setupStep") {
                var n = app.schoolSettings; n.cls = "11-3"; app.setSchoolSettings(n)
                step = t == "groups" ? .groups : t == "stop" ? .stop : .late
            }
            await app.school.loadClasses()
        }
    }
    private var title: String {
        switch step { case .cls: "Which class?"; case .groups: "Which groups?"; case .stop: "Which bus stop?"; case .late: "Can you come late?" }
    }
    private var note: String {
        switch step {
        case .cls: "Your lessons and tests come from the school’s site by themselves."
        case .groups: "Some lessons split. Tick yours, so your day starts and ends right."
        case .stop: "Where you get on in the morning."
        case .late: "Some classes may arrive after the first lesson starts."
        }
    }
    private func go(_ s: Step) { withAnimation(Look.spring) { step = s } }
    private func wait(_ id: String) {
        waiting = true
        Task {
            for _ in 0..<60 {
                if app.school.cls == id && (app.school.fetchedAt != nil || app.school.failed) { break }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            go(app.school.groupSubjects.isEmpty ? .stop : .groups)
            waiting = false
        }
    }
    private func finish() {
        if !app.isSetUp { app.skipSetup() }
        Buzz.done()
        withAnimation(Look.spring) { app.setupOpen = false }
        app.refreshTrips()
        Task { await Trips.askPermission() }
    }
}
