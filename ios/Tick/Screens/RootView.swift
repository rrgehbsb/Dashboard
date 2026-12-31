import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        Group {
            if (app.signedIn || app.demo) && app.setupOpen { SetupFlow() }
            else if app.signedIn || app.demo { MainView() }
            else { SignInView(app: "Tick", line: "Your day, to the minute.") { try await app.signIn(email: $0, password: $1) } create: { try await app.signUp(name: $0, email: $1, password: $2) } }
        }
        .task { await app.wake() }
        // every change reaches the Home Screen too
        .onChange(of: "\(app.dash?.rev ?? 0) \(app.schoolRow?.rev ?? 0) \(app.settingsRow?.rev ?? 0)") { Snap.soon(app) }
        .onOpenURL { u in
            if u.host() == "add" { app.addOpen = true }
        }
    }
}

enum Spot: Hashable { case today, week, friends, add }

struct MainView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var spot: Spot = {
        switch UserDefaults.standard.string(forKey: "tab") { case "week", "1": .week; case "friends", "3": .friends; default: .today }
    }()

    var body: some View {
        @Bindable var app = app
        // the round button on the right isn't a page: it opens the add box over whatever you're on
        let pick = Binding(get: { spot }, set: { s in if s == .add { Buzz.tap(); app.addOpen = true } else { spot = s } })
        TabView(selection: pick) {
            Tab("Today", systemImage: "calendar.day.timeline.left", value: Spot.today) { page { TodayView(spot: $spot) } }
            Tab("Week", systemImage: "calendar", value: Spot.week) { page { WeekView() } }
            Tab("Friends", systemImage: "person.2", value: Spot.friends) { page { FriendsView() } }
            Tab("Add", systemImage: "plus", value: Spot.add, role: .round) { Color.clear }
        }
        .tint(pal.ink)
        .tabBarMinimizeBehavior(.onScrollDown)
        .overlay(alignment: .bottom) {
            if let u = app.undo {
                UndoBar(text: u.text) { withAnimation(Look.quick) { app.runUndo() } }
                    .id(u.id)
                    .padding(.bottom, 62)
            }
        }
        .animation(Look.quick, value: app.undo?.id)
        .sheet(isPresented: $app.addOpen) { AddSheet().sheetLook(pal, app) }
        .task {
            // for testing: launch with -page you|add
            guard app.demo, let s = UserDefaults.standard.string(forKey: "page") else { return }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if s == "you" { app.youOpen = true } else if s == "add" { app.addOpen = true }
        }
    }

    private func page<V: View>(@ViewBuilder _ v: () -> V) -> some View {
        ZStack { pal.bg.ignoresSafeArea(); v() }
    }
}

extension View {
    /// Every sheet: same black, same model, a grabber, nothing else.
    func sheetLook(_ pal: Palette, _ app: AppModel) -> some View {
        environment(app).environment(\.pal, pal)
            .foregroundStyle(pal.ink)
            .dynamicTypeSize(Look.sizes)
            .presentationDragIndicator(.visible)
            .presentationBackground(pal == .dark ? Color(white: 0.055) : pal.bg)
            .preferredColorScheme(pal == .dark ? .dark : .light)
    }
}
