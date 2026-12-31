import SwiftUI

/// Type it the way you'd say it. The days below follow what you typed, or tap one yourself.
struct AddSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var text = UserDefaults.standard.string(forKey: "addText") ?? ""
    @State private var ahead = 0                // days from today
    @State private var turned = false           // you tapped a day
    @State private var last: String? = nil      // "Math test, Thursday" (just added)
    @FocusState private var focus: Bool

    var body: some View {
        let day = IL.add(IL.today, ahead), tests = tests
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
            Chips(all: (0...180).map { chip($0, tests) }, on: ahead) { turned = true; ahead = $0 }
                .padding(.top, 8)
            Button("Add") { save(stay: false) }.buttonStyle(MainButton()).disabled(p == nil)
                .padding(.horizontal, Look.side).padding(.top, 18)
            Spacer(minLength: 0)
        }
        .presentationDetents([.height(340), .large])
        .onAppear { focus = true; follow() }
        .sensoryFeedback(.success, trigger: last)
    }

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
    /// The day follows what you typed.
    private func follow() {
        guard let p = SmartAdd.parse(text, defaultDk: IL.today) else { turned = false; return }
        guard p.dateGiven else { return }
        turned = false
        ahead = min(180, max(0, IL.daysFrom(p.dk)))
    }
    private var tests: Set<String> { Set(app.schoolItems(days: 180).filter { $0.kind == "test" }.map(\.dk)) }
    /// "Thu", and under it "7 Jan" (and that there's a test that day).
    private func chip(_ u: Int, _ tests: Set<String>) -> Chips.One {
        let dk = IL.add(IL.today, u)
        return .init(id: u, top: u == 0 ? "Today" : u == 1 ? "Tomorrow" : IL.dayShort[IL.weekday(dk)],
                     under: "\(IL.dayNum(dk)) \(IL.monthShort[IL.month(dk) - 1])" + (tests.contains(dk) ? ", test" : ""))
    }
    private func save(stay: Bool) {
        guard let p = parsed(IL.add(IL.today, ahead)) else { if stay { dismiss() }; return }
        withAnimation(Look.spring) { app.add(p) }
        last = "\(p.title), \(IL.whenMid(p.dk))"
        text = ""; turned = false
        if stay { ahead = 0 } else { dismiss() }
    }
}
