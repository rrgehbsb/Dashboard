import SwiftUI

/// Everything you set yourself.
struct TankYouView: View {
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var path = NavigationPath()
    enum Page: String, Hashable { case plan, itself }

    var body: some View {
        let g = app.goal, s = app.shows
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 40) {
                    Text(app.name).face(.number(64)).lineLimit(1).minimumScaleFactor(0.5).padding(.leading, -3)
                    if s.gym {
                        Part(title: "Gym") {
                            NavigationLink(value: Page.plan) { ValueLine(label: "Workouts", value: plan) }.buttonStyle(PressRow())
                            NavigationLink(value: Page.itself) { ValueLine(label: "Start by itself", value: "How") }.buttonStyle(PressRow())
                            RulerField(label: "Rest", note: "When a lift hasn’t got its own. Turn the ruler while you rest and it’s remembered.", value: app.restSeconds, range: 30...300, step: 15, big: 60, text: { IL.clock(Double($0)) }) { app.setRestSeconds($0) }
                        }
                    }
                    if s.food {
                        Part(title: "Food") {
                            SwitchLine(label: "Eat up to a goal", on: g.kcal != nil) { v in withAnimation(Look.spring) { app.setGoal(v ? Goal(kcal: 2500, protein: 120) : Goal()) } }
                            SwitchLine(label: "Photos of your food", note: "Claude looks at them, for about 2 cents each.", on: app.photos) { app.setPhotos($0) }
                            if let k = g.kcal {
                                RulerField(label: "Calories a day", value: k, range: 1600...4500, step: 50, big: 250, text: { $0.formatted() }) { app.setGoal(Goal(kcal: $0, protein: g.protein)) }
                                RulerField(label: "Protein a day", value: g.protein ?? 120, range: 40...250, step: 5, big: 25, text: { "\($0) g" }) { app.setGoal(Goal(kcal: g.kcal, protein: $0)) }
                            }
                        }
                    }
                    Part(title: "This app") {
                        SwitchLine(label: "Gym", on: s.gym) { v in if v || s.food { withAnimation(Look.spring) { app.setShows(gym: v, food: s.food) } } }
                        SwitchLine(label: "Food", on: s.food) { v in if v || s.gym { withAnimation(Look.spring) { app.setShows(gym: s.gym, food: v) } } }
                        SwitchLine(label: "White look", on: app.light) { app.light = $0 }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Button("Sign out") { dismiss(); app.signOut() }.face(.body).foregroundStyle(pal.dim).frame(minHeight: 48)
                        Text("Tank \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""). Barcodes come from Open Food Facts.").face(.small).foregroundStyle(pal.faint).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, Look.side).padding(.top, 40).padding(.bottom, 60)
            }
            .toolbar(.hidden, for: .navigationBar)
            .background(.clear)
            .navigationDestination(for: Page.self) { p in switch p { case .plan: PlanPage(); case .itself: ItselfPage() } }
        }
        .task { if app.demo, let p = UserDefaults.standard.string(forKey: "you").flatMap(Page.init) { path.append(p) } }
    }
    private var plan: String { let w = app.workouts; return w.isEmpty ? "Pick yours" : w.count > 3 ? "\(w.count)" : w.map(\.name).joined(separator: ", ") }
}

/// The first set on the lock screen when you get there, without opening anything.
private struct ItselfPage: View {
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.openURL) private var openURL
    var body: some View {
        PickerPage(title: "Start by itself", note: "Your first set waits on the lock screen. Press Done after every set and the phone never has to open.") {
            VStack(alignment: .leading, spacing: 30) {
                Part(title: "At your gym time") {
                    SwitchLine(label: "Use my routine", note: time, on: app.offers) { app.setOffers($0) }
                }
                Part(title: "When you walk in") {
                    VStack(alignment: .leading, spacing: 18) {
                        step("Open Shortcuts and tap Automation at the bottom, then +.")
                        step("Pick Arrive and choose your gym.")
                        step("Choose Run Immediately, then Next.")
                        step("Search for Tank and pick Start my workout.")
                        Button("Open Shortcuts") { openURL(URL(string: "shortcuts://")!) }.buttonStyle(MainButton()).padding(.top, 6)
                    }
                    .padding(.top, 8)
                }
            }
        }
    }
    private var time: String {
        for i in 0..<7 { let d = IL.add(IL.today, i); if let g = app.gymTime(d), i > 0 || g.start > IL.nowMin { return "Next: \(IL.whenMid(d)) at \(IL.hhmm(g.start)), from your routine in Tick." } }
        return "Add “Gym” to your routine in Tick, with its days and time."
    }
    private func step(_ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Capsule().fill(pal.ink).frame(width: 14, height: 2.5).offset(y: -5)
            Text(s).face(.body).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
    }
}
