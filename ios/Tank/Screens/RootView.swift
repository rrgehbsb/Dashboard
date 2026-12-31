import SwiftUI

struct RootView: View {
    @Environment(TankModel.self) private var app
    @State private var setup = false
    var body: some View {
        Group {
            if !(app.signedIn || app.demo) { SignInView(app: "Tank", line: "The gym and your food, without the work.") { try await app.signIn(email: $0, password: $1) } create: { try await app.signUp(name: $0, email: $1, password: $2) } }
            else if setup { TankSetup { asked = true; withAnimation(Look.spring) { setup = false } } }
            else { MainView() }
        }
        .task { await app.wake() }
        .onChange(of: app.fresh, initial: true) { _, f in
            guard f, !asked else { return }
            setup = app.demo ? UserDefaults.standard.bool(forKey: "demoNew") : app.workouts.isEmpty && app.fedDays.isEmpty && app.bites(IL.today).isEmpty && app.goal.kcal == nil
        }
        .onOpenURL { u in if u.host() == "eat" { app.eatOpen = true } else if u.host() == "gym" { app.wantGym = true } }
    }
    private var asked: Bool {
        get { UserDefaults.standard.bool(forKey: "tank.asked") && !app.demo }
        nonmutating set { if !app.demo { UserDefaults.standard.set(newValue, forKey: "tank.asked") } }
    }
}

enum Spot: Hashable { case gym, food, eat }

struct MainView: View {
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var spot: Spot = .food
    @AppStorage("tank.tab") private var tab = "food"

    var body: some View {
        @Bindable var app = app
        // the round button isn't a page: it opens the food box, from wherever you are
        let pick = Binding(get: { spot }, set: { s in if s == .eat { Buzz.tap(); app.eatOpen = true } else { spot = s; if !app.demo { tab = s == .gym ? "gym" : "food" } } })
        TabView(selection: pick) {
            if app.shows.gym { Tab("Gym", systemImage: "dumbbell", value: Spot.gym) { page { GymView() } } }
            if app.shows.food { Tab("Food", systemImage: "fork.knife", value: Spot.food) { page { FoodView() } } }
            if app.shows.food { Tab("Add food", systemImage: "plus", value: Spot.eat, role: .round) { Color.clear } }
        }
        .tint(pal.ink)
        .tabBarMinimizeBehavior(.onScrollDown)
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if let u = app.undo { UndoBar(text: u.text) { withAnimation(Look.quick) { app.runUndo() } }.id(u.id) }
                else if let t = app.foodNote { Note(text: t).onTapGesture { withAnimation(Look.quick) { app.foodNote = nil } } }
            }
            .padding(.bottom, 62)
        }
        .animation(Look.quick, value: app.undo?.id)
        .sheet(isPresented: $app.eatOpen) { EatSheet().sheetLook(pal, app) }
        .sheet(isPresented: $app.youOpen) { TankYouView().sheetLook(pal, app) }
        .onChange(of: app.wantGym) { _, w in if w { spot = .gym; app.wantGym = false } }
        .onChange(of: app.fresh, initial: true) { _, f in if f { open() } }
        .task { await test() }
    }
    private func page<V: View>(@ViewBuilder _ v: () -> V) -> some View { ZStack { pal.bg.ignoresSafeArea(); v() } }

    /// At the gym it opens on the gym, else on what you used last.
    private func open() {
        let t = UserDefaults.standard.string(forKey: "tab") ?? (app.atGym ? "gym" : app.demo ? "food" : tab)
        spot = t == "gym" && app.shows.gym || !app.shows.food ? .gym : .food
    }

    /// Only for testing: open a page or sheet with a launch argument.
    private func test() async {
        let d = UserDefaults.standard
        guard app.demo || Supa.pretend != nil else { return }
        try? await Task.sleep(nanoseconds: 700_000_000)
        if d.string(forKey: "page") == "you" { app.youOpen = true }
        if d.string(forKey: "sheet") == "eat" { app.eatOpen = true }
        for _ in 0..<d.integer(forKey: "sets") { app.lastPress = .distantPast; app.done() }
        if d.bool(forKey: "ready") { app.rested(); app.undo = nil }
        if let t = d.string(forKey: "eat") { await app.eat(t) }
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

/// What the page is about on the left, you on the right.
struct TopLine<L: View>: View {
    @ViewBuilder var left: L
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        HStack {
            left
            Spacer()
            Button { app.youOpen = true } label: {
                Text(String(app.name.prefix(1)).uppercased()).face(.small, .semibold).foregroundStyle(pal.ink).frame(width: 40, height: 40)
            }
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("You: settings")
        }
        .padding(.top, 6).padding(.horizontal, Look.side)
    }
}

/// The huge number with what it counts beside it.
struct Huge: View {
    let text: String
    var unit = ""
    var value: Double = 0
    @Environment(\.pal) private var pal
    /// As big as "102.5 kg" allows.
    static var size: CGFloat { min(150, (UIScreen.main.bounds.width - 2 * Look.side - 50) / 2.68) }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text).face(.number(Self.size)).contentTransition(.numericText(value: value)).lineLimit(1).minimumScaleFactor(0.5)
            if !unit.isEmpty { Text(unit).face(.lead).foregroundStyle(pal.faint).lineLimit(1).fixedSize() }
        }
        .padding(.top, -Self.size * 0.1).padding(.leading, -Self.size * 0.045)
        .accessibilityElement(children: .combine)
    }
}

/// Round buttons and icons: they give a little under your finger.
struct Press: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? 0.94 : 1).opacity(c.isPressed ? 0.8 : 1).animation(.easeOut(duration: 0.13), value: c.isPressed)
    }
}

extension View {
    func sheetLook(_ pal: Palette, _ app: TankModel) -> some View {
        environment(app).environment(\.pal, pal)
            .foregroundStyle(pal.ink)
            .dynamicTypeSize(Look.sizes)
            .presentationDragIndicator(.visible)
            .presentationBackground(pal == .dark ? Color(white: 0.055) : pal.bg)
            .preferredColorScheme(pal == .dark ? .dark : .light)
    }
}
