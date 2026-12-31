import SwiftUI

/// Type it the way you'd say it. The ruler jumps to the day you named; or turn it yourself.
struct AddSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var text = UserDefaults.standard.string(forKey: "addText") ?? ""
    @State private var motor = RulerMotor(0, in: 0...180, step: 1, bigStep: 7, snap: 1)
    @State private var turned = false           // you picked the day on the ruler
    @State private var last: String? = nil      // "Math test, Thursday" (just added)
    @FocusState private var focus: Bool
    private let per: CGFloat = 30

    var body: some View {
        let day = IL.add(IL.today, Int(motor.value.rounded()))
        let p = parsed(day)
        VStack(alignment: .leading, spacing: 0) {
            TextField("", text: $text, prompt: Text("Math test Thursday").foregroundStyle(pal.hair), axis: .vertical)
                .face(.title).lineLimit(1...3)
                .focused($focus).submitLabel(.return)
                .onChange(of: text) { _, t in
                    if t.contains("\n") { text = t.replacingOccurrences(of: "\n", with: ""); save(stay: true); return }
                    follow()
                }
                .padding(.horizontal, Look.side).padding(.top, 40)
            Text(p.map(say) ?? last.map { "Added: \($0)" } ?? "A to-do, homework or a test.")
                .face(.body).foregroundStyle(pal.dim).contentTransition(.opacity)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44, alignment: .topLeading)
                .padding(.horizontal, Look.side).padding(.top, 10)
            RulerFace(value: motor.value, perUnit: per, step: 1, range: 0...180, height: 96, base: 52, handHeight: 40,
                      mark: { u in mark(Int(u)) },
                      label: { u in label(Int(u)) })
                .rulerDrag(motor, perUnit: per)
                .padding(.top, 4)
                .accessibilityElement().accessibilityLabel("Day").accessibilityValue(IL.when(day))
                .accessibilityAdjustableAction { d in turned = true; motor.glide(to: motor.value.rounded() + (d == .increment ? 1 : -1)) }
            Button("Add") { save(stay: false) }.buttonStyle(MainButton()).disabled(p == nil)
                .padding(.horizontal, Look.side).padding(.top, 14)
            Spacer(minLength: 0)
        }
        .presentationDetents([.height(340), .large])
        .onAppear { focus = true; follow() }
        .onChange(of: motor.moving) { _, m in if m && !gliding { turned = true } }
        .sensoryFeedback(.success, trigger: last)
    }

    @State private var gliding = false

    private func parsed(_ day: String) -> Parsed? {
        guard var p = SmartAdd.parse(text, defaultDk: day) else { return nil }
        if turned { p.dk = day }
        return p
    }
    /// "A test, Thursday 7 Jan." / "To do today at 20:30."
    private func say(_ p: Parsed) -> String {
        let d = IL.daysFrom(p.dk)
        let when = d == 0 ? "today" : d == 1 ? "tomorrow" : d < 7 ? "\(IL.when(p.dk)) \(IL.dayNum(p.dk)) \(IL.monthShort[IL.month(p.dk) - 1])" : IL.when(p.dk)
        let what = p.kind == .test ? "A test" : p.kind == .homework ? "Homework for" : "To do"
        return "\(what)\(p.kind == .test ? "," : "") \(when)\(p.at.map { " at \(IL.hhmm($0))" } ?? "")."
    }
    /// The ruler follows the day you typed.
    private func follow() {
        guard let p = SmartAdd.parse(text, defaultDk: IL.today) else { turned = false; return }
        guard p.dateGiven else { return }
        turned = false; gliding = true
        motor.glide(to: Double(min(180, max(0, IL.daysFrom(p.dk)))), clicks: true)
        Task { try? await Task.sleep(nanoseconds: 100_000_000); gliding = false }
    }
    private func mark(_ u: Int) -> Mark {
        let dk = IL.add(IL.today, u), wd = IL.weekday(dk)
        let busy = tests.contains(dk)
        return Mark(height: busy ? 34 : wd == 0 ? 22 : 12, opacity: busy ? 0.95 : wd == 0 ? 0.6 : wd > 4 ? 0.2 : 0.38)
    }
    private var tests: Set<String> { Set(app.schoolItems(days: 180).filter { $0.kind == "test" }.map(\.dk)) }
    private func label(_ u: Int) -> String? {
        if u == 0 { return "Today" }
        let dk = IL.add(IL.today, u)
        let short = "\(IL.dayShort[IL.weekday(dk)]) \(IL.dayNum(dk))"
        if u == 11 { return IL.weekday(dk) == 0 ? short : nil }
        if u < 12 { return u % 2 == 0 && !(u == 10 && IL.weekday(IL.add(dk, 1)) == 0) ? short : nil }
        return IL.weekday(dk) == 0 ? "\(IL.dayNum(dk)) \(IL.monthShort[IL.month(dk) - 1])" : nil
    }
    private func save(stay: Bool) {
        guard let p = parsed(IL.add(IL.today, Int(motor.value.rounded()))) else { if stay { dismiss() }; return }
        withAnimation(Look.spring) { app.add(p) }
        last = "\(p.title), \(IL.whenMid(p.dk))"
        text = ""; turned = false
        if stay { motor.glide(to: 0) } else { dismiss() }
    }
}
