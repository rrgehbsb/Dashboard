import SwiftUI

/// The first open: what you train and how much you want to eat. Two questions, nothing to type.
struct TankSetup: View {
    let done: () -> Void
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    enum Step: Equatable { case train, lifts(String), food }
    @State private var step: Step = .train
    @State private var kcal = 2500
    @State private var protein = 120
    @State private var gym = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            pal.bg.ignoresSafeArea()
            Group {
                switch step {
                case .train:
                    page {
                        SplitList { s in gym = true; if let s { go(.lifts(s.name)) } else { go(.food) } }
                        Button("No gym, only food") { gym = false; go(.food) }.face(.body).foregroundStyle(pal.faint).frame(minHeight: 56)
                    }
                case .lifts(let n):
                    if let s = Lifts.splits.first(where: { $0.name == n }) {
                        LiftPicker(split: s, top: 14, back: { go(.train) }) { app.saveWorkouts($0); go(.food) }
                    }
                case .food:
                    page {
                        RulerField(label: "Calories a day", value: kcal, range: 1600...4500, step: 50, big: 250, text: { "\($0.formatted())" }) { kcal = $0 }
                        RulerField(label: "Protein a day", value: protein, range: 40...250, step: 5, big: 25, text: { "\($0) g" }) { protein = $0 }
                        Button("Start") { app.setGoal(Goal(kcal: kcal, protein: protein)); end(food: true) }.buttonStyle(MainButton()).padding(.top, 26)
                        Button("Count without a goal") { end(food: true) }.face(.body).foregroundStyle(pal.dim).frame(maxWidth: .infinity, minHeight: 52)
                        if gym { Button("No food, only the gym") { end(food: false) }.face(.body).foregroundStyle(pal.faint).frame(maxWidth: .infinity, minHeight: 52) }
                    }
                }
            }
            .id("\(step)").transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
        }
        .foregroundStyle(pal.ink)
        .task {
            guard app.demo, let s = UserDefaults.standard.string(forKey: "setupStep") else { return }
            step = s == "food" ? .food : .lifts(Lifts.splits[0].name)
        }
    }
    private func page<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if step != .train { StepBack { go(.train) }.padding(.bottom, 22) }
                Text(title).face(.title).fixedSize(horizontal: false, vertical: true)
                Text(note).face(.body).foregroundStyle(pal.dim).lineSpacing(2).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 0) { content() }.padding(.top, 18)
            }
            .padding(.horizontal, Look.side).padding(.top, step == .train ? 46 : 14).padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
    }
    private var title: String { step == .food ? "How much do you want to eat?" : "What do you train?" }
    private var note: String {
        switch step {
        case .train, .lifts: "Tank keeps the weight ready for every set. At the gym you only press Done."
        case .food: "You’ll say what you ate in your own words. Not sure how much is right? Count without a goal first, and see what a normal day is."
        }
    }
    private func go(_ s: Step) { withAnimation(Look.spring) { step = s } }
    private func end(food: Bool) { app.setShows(gym: gym, food: food); Buzz.done(); done() }
}
