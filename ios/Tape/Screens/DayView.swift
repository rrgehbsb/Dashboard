import SwiftUI

/// Your school day in about half an hour, in your teachers' own words. While a lesson is being
/// taped, this page is the recorder.
struct DayView: View {
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var day: String?
    @State private var motor = RulerMotor(0, in: 0...1, step: 2, bigStep: 60)
    @State private var asks = false

    var body: some View {
        ZStack {
            if app.rec.running { LiveView().transition(.opacity) }
            else if let dk = day ?? app.tapes.lastDay { page(dk).transition(.opacity) }
            else { EmptyDay().transition(.opacity) }
        }
        .animation(Look.quick, value: app.rec.running)
        .sheet(isPresented: Bindable(app).youOpen) { TapeYouView().sheetLook(pal, app) }
        .sheet(isPresented: $asks) { AsksSheet(dk: day ?? app.tapes.lastDay ?? IL.today).sheetLook(pal, app) }
        .task {
            guard app.demo else { return }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if UserDefaults.standard.string(forKey: "sheet") == "asks" { asks = true }
        }
    }

    private func page(_ dk: String) -> some View {
        let reel = app.reel(day: dk), marks = TapeMarks(reel, app), list = app.tapes.on(dk)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TopLine(text: IL.longDate(dk))
                DayHead(dk: dk, reel: reel, motor: motor)
                TapeRuler(reel: reel, marks: marks, motor: motor).padding(.top, 10)
                TapeButtons(reel: reel, motor: motor).padding(.horizontal, Look.side).padding(.top, 6)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(list) { l in LessonRow(lesson: l, minutes: reel.length(of: l.id) / 60, on: app.deck.isOn(reel.key) && app.deck.id == l.id) }
                    asksLine(dk)
                }
                .padding(.horizontal, Look.side).padding(.top, 26)
                earlier(dk).padding(.horizontal, Look.side).padding(.top, 34)
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .refreshable { await app.wake() }
        .id(dk)
    }

    /// One sentence about homework and tests, instead of a list.
    @ViewBuilder private func asksLine(_ dk: String) -> some View {
        let l = app.tapes.on(dk), hw = l.filter { !($0.notes?.homework ?? []).isEmpty }, ts = l.filter { !($0.notes?.tests ?? []).isEmpty }
        if !hw.isEmpty || !ts.isEmpty {
            Button { asks = true } label: {
                Text(Self.sentence(hw.map(\.name), ts.map { ($0.name, app.due($0, $0.notes!.tests[0])) }))
                    .face(.body).foregroundStyle(pal.dim).lineSpacing(2)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            }
            .buttonStyle(PressRow()).padding(.top, 14).accessibilityHint("Shows them")
        }
    }
    static func sentence(_ hw: [String], _ tests: [(String, String)]) -> String {
        var out = ""
        let names = hw.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        if !names.isEmpty { out = "Homework in \(ListFormatter.localizedString(byJoining: names))" }
        if let t = tests.first { out += (out.isEmpty ? "" : ", and a ") + "\(t.0) test \(IL.daysFrom(t.1) > 6 ? "on " : "")\(IL.whenMid(t.1))" }
        return out + ". It’s all in Tick."
    }

    @ViewBuilder private func earlier(_ dk: String) -> some View {
        let days = Array(Set(app.tapes.list.map(\.dk))).sorted(by: >).filter { $0 != dk }.prefix(6)
        if !days.isEmpty {
            Part(title: "Other days") {
                ForEach(days, id: \.self) { d in
                    let r = app.reel(day: d)
                    Button {
                        Buzz.tap()
                        withAnimation(Look.quick) { day = d == app.tapes.lastDay ? nil : d }
                        if !app.deck.playing { app.deck.load(r) }
                    } label: { ValueLine(label: IL.when(d), value: "\(r.stops.count) lessons, \(max(1, Int((r.length / 60).rounded()))) min") }
                        .buttonStyle(PressRow())
                }
            }
        }
    }
}

/// The date on the left, you on the right.
struct TopLine: View {
    let text: String
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        HStack {
            Text(text).face(.small, .medium).foregroundStyle(pal.faint)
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

/// "Today in 38:20". Once it plays: which lesson, what's left, and the words as they're said.
private struct DayHead: View {
    let dk: String
    let reel: Reel
    let motor: RulerMotor
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    private var big: CGFloat { min(150, (UIScreen.main.bounds.width - 2 * Look.side) / 2.66) }

    var body: some View {
        let u = motor.value, busy = app.deck.isOn(reel.key) && app.deck.playing || motor.moving || u > 1
        let spot = reel.spot(u), l = spot.flatMap { app.tapes.all[$0.id] }
        VStack(alignment: .leading, spacing: 0) {
            Text(busy ? l?.name ?? "" : "\(IL.when(dk)) in").face(.title)
                .contentTransition(.opacity).animation(Look.quick, value: busy ? l?.id : dk)
                .frame(minHeight: 46, alignment: .bottomLeading).padding(.top, 22)
            BigCount(seconds: max(0, reel.length - u), size: big)
                .padding(.top, -big * 0.1).padding(.leading, -big * 0.045)
            Group {
                if busy, let s = spot, let l, let w = Words.at(app.tapes.lines(l.id), s.t) {
                    Text(w.s).face(.body).foregroundStyle(pal.ink).lineSpacing(2).lineLimit(3)
                        .hebrew().frame(maxWidth: .infinity, alignment: .trailing)
                        .id(w.t).transition(.blurReplace)
                } else {
                    Text(rest).face(.body).foregroundStyle(pal.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(minHeight: 66, alignment: .top).padding(.top, -4)
        }
        .foregroundStyle(pal.ink)
        .padding(.horizontal, Look.side)
    }
    private var rest: String {
        if let r = app.tapes.on(dk).first(where: { app.reading.contains($0.id) }) { return "Claude is reading \(r.name)." }
        let n = reel.stops.count
        return n == 1 ? "One lesson, in your teacher’s own words." : "\(n) lessons, in your teachers’ own words."
    }
}

enum Words {
    /// The line being said at `t`.
    static func at(_ l: [Line], _ t: Double) -> Line? {
        var lo = 0, hi = l.count - 1
        guard hi >= 0, l[0].t <= t + 0.3 else { return l.first }
        while lo < hi { let m = (lo + hi + 1) / 2; if l[m].t <= t + 0.3 { lo = m } else { hi = m - 1 } }
        return l[lo]
    }
}

/// One lesson in a list: its mark (heard or not), what it was about, how long the short version is.
struct LessonRow: View {
    let lesson: Lesson
    let minutes: Double
    var on = false
    var byDate = false
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Button { Buzz.done(); app.tapes.change(lesson.id) { $0.heard.toggle() } } label: {
                TickMark(done: lesson.heard, size: 24).frame(width: 44, height: 56, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(lesson.heard ? "Heard" : "Not heard yet")
            NavigationLink(value: lesson.id) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(byDate ? IL.when(lesson.dk) : lesson.name).face(.body, on ? .semibold : .regular).foregroundStyle(lesson.heard && !on ? pal.faint : pal.ink)
                        Text(second).face(.small).foregroundStyle(pal.faint).multilineTextAlignment(.leading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text("\(max(1, Int(minutes.rounded()))) min").face(.small).monospacedDigit().foregroundStyle(pal.faint)
                }
                .padding(.vertical, 8).frame(minHeight: 56)
            }
            .buttonStyle(PressRow())
        }
    }
    private var second: String {
        if !lesson.title.isEmpty { return "\u{2068}\(lesson.title)\u{2069}" }
        if app.reading.contains(lesson.id) { return "Claude is reading it" }
        return lesson.state == .taped ? "Writing it down" : IL.hhmm(lesson.start)
    }
}

/// A new account, or a phone that never taped anything.
private struct EmptyDay: View {
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        let next = (0..<8).lazy.compactMap { i -> (String, Slot)? in let d = IL.add(IL.today, i); return app.slots(d).first { i > 0 || $0.end > IL.nowMin }.map { (d, $0) } }.first
        VStack(alignment: .leading, spacing: 0) {
            TopLine(text: IL.longDate(IL.today))
            VStack(alignment: .leading, spacing: 0) {
                Text(next.map { "\($0.0 == IL.today ? "" : IL.when($0.0) + ", ")\(Subjects.name($0.1.subject)) at" } ?? "Nothing on tape").face(.title).padding(.top, 22).fixedSize(horizontal: false, vertical: true)
                if let n = next { Text(IL.hhmm(n.1.start)).face(.number(128)).padding(.top, -12).padding(.leading, -6) }
                Text("Tap the microphone when your first lesson starts. Tape follows your timetable by itself, leaves out the breaks, and stops after the last lesson.")
                    .face(.body).foregroundStyle(pal.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, next == nil ? 10 : -4)
            }
            .padding(.horizontal, Look.side)
            Spacer()
        }
        .foregroundStyle(pal.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The homework and tests Claude heard that day. Ticked = it's in Tick.
struct AsksSheet: View {
    let dk: String
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("In Tick").face(.title)
                Text("Untick what you don’t want there.").face(.body).foregroundStyle(pal.dim).padding(.top, 6)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(app.tapes.on(dk)) { l in AskLines(lesson: l, names: true) }
                }
                .padding(.top, 18)
            }
            .padding(.horizontal, Look.side).padding(.top, 40).padding(.bottom, 30)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .presentationDetents([.medium, .large])
    }
}

struct AskLines: View {
    let lesson: Lesson
    var names = false
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        let n = lesson.notes
        ForEach(Array((n?.homework ?? []).enumerated()), id: \.offset) { i, a in line("homework", i, a, names ? "\(lesson.name), for \(IL.whenMid(app.due(lesson, a)))" : "Homework for \(IL.whenMid(app.due(lesson, a)))") }
        ForEach(Array((n?.tests ?? []).enumerated()), id: \.offset) { i, a in line("tests", i, a, "\(names ? lesson.name + " test" : "Test"), \(a.dk.map { IL.when($0) } ?? "no date yet")") }
    }
    private func line(_ kind: String, _ i: Int, _ a: Notes.Ask, _ when: String) -> some View {
        let on = a.tick != nil && a.tick != "-"
        return Button { Buzz.tap(); withAnimation(Look.spring) { app.put(lesson, kind, i, on: !on) } } label: {
            HStack(alignment: .top, spacing: 0) {
                TickMark(done: on, size: 24, faint: false).opacity(on ? 1 : 0.5).frame(width: 44, height: 26, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\u{2068}\(a.text)\u{2069}").face(.body).foregroundStyle(pal.ink)
                    Text(when).face(.small).foregroundStyle(pal.faint)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 9).frame(minHeight: 56)
        }
        .buttonStyle(PressRow()).accessibilityValue(on ? "In Tick" : "Not in Tick")
    }
}
