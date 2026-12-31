import SwiftUI

/// Everything you have on tape, by subject, starting with the test that's coming first.
struct SubjectsView: View {
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var q = UserDefaults.standard.string(forKey: "find") ?? ""
    @State private var hits: [Tapes.Hit] = []
    @State private var looking = false
    private var big: CGFloat { min(150, (UIScreen.main.bounds.width - 2 * Look.side) / 2.66) }

    var body: some View {
        let tests = app.subjects.compactMap { s in app.nextTest(s).map { (s, $0) } }.sorted { $0.1 < $1.1 }
        let have = Set(app.tapes.list.map(\.subject)).subtracting([""])
        let list = tests.map(\.0) + app.subjects.filter { s in have.contains(s) && !tests.contains { $0.0 == s } }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TopLine(text: "\(app.tapes.list.count) lessons on tape")
                VStack(alignment: .leading, spacing: 0) {
                    if q.isEmpty { head(tests.first) }
                    TextField("", text: $q, prompt: Text("Find a word a teacher said").foregroundStyle(pal.faint)).face(.lead)
                        .autocorrectionDisabled().submitLabel(.search).frame(minHeight: 56).padding(.top, q.isEmpty ? 14 : 22)
                    if q.isEmpty {
                        ForEach(list, id: \.self) { s in
                            NavigationLink(value: SubjectPage(name: s)) { row(s, tests.first { $0.0 == s }?.1) }.buttonStyle(PressRow())
                        }
                        if list.isEmpty { Text("Your subjects show up here after the first lesson.").face(.body).foregroundStyle(pal.dim).fixedSize(horizontal: false, vertical: true).padding(.top, 8) }
                    } else { found }
                }
                .padding(.horizontal, Look.side)
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(pal.ink)
        .task(id: q) {
            let w = q.trimmingCharacters(in: .whitespaces)
            guard w.count > 1 else { hits = []; return }
            looking = true
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            hits = await app.tapes.find(w)
            looking = false
        }
    }

    @ViewBuilder private func head(_ t: (String, String)?) -> some View {
        if let (s, dk) = t {
            let n = IL.daysFrom(dk), r = app.reel(subject: s)
            NavigationLink(value: SubjectPage(name: s)) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(n == 0 ? "\(Subjects.name(s)) test" : "\(Subjects.name(s)) test in").face(.title).frame(minHeight: 46, alignment: .bottomLeading).padding(.top, 22)
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(n == 0 ? "today" : "\(n)").face(.number(big))
                        if n > 0 { Text(n == 1 ? "day" : "days").face(.title).foregroundStyle(pal.dim) }
                    }
                    .padding(.top, -big * 0.1).padding(.leading, -big * 0.045)
                    Text(r.length > 60 ? "What was said since the last one, in \(Self.long(r.length))." : "Nothing on tape for it yet.").face(.body).foregroundStyle(pal.dim).fixedSize(horizontal: false, vertical: true).padding(.top, -4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(PressRow())
        } else { Text("Your subjects").face(.title).padding(.top, 22) }
    }
    static func long(_ s: Double) -> String {
        let m = max(1, Int((s / 60).rounded()))
        return m < 60 ? "\(m) minutes" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
    }
    private func row(_ s: String, _ test: String?) -> some View {
        let l = app.tapes.of(s)
        return HStack(alignment: .firstTextBaseline, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(Subjects.name(s)).face(.lead).foregroundStyle(pal.ink)
                Text(test.map { "Test \(IL.daysFrom($0) > 6 ? "on " : "")\(IL.whenMid($0))" } ?? l.first.map { "\u{2068}\($0.title.isEmpty ? IL.when($0.dk) : $0.title)\u{2069}" } ?? "").face(.small).foregroundStyle(pal.faint)
            }
            Spacer(minLength: 0)
            Text(l.isEmpty ? "" : l.count == 1 ? "1 lesson" : "\(l.count) lessons").face(.small).monospacedDigit().foregroundStyle(pal.faint)
        }
        .frame(minHeight: 64)
    }
    @ViewBuilder private var found: some View {
        if hits.isEmpty { Text(looking ? "Looking" : "Nobody said that yet.").face(.body).foregroundStyle(pal.dim).padding(.top, 8) }
        ForEach(hits) { h in
            if let l = app.tapes.all[h.lesson] {
                NavigationLink(value: Moment(lesson: h.lesson, t: h.line.t)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(l.name), \(IL.whenMid(l.dk)), minute \(Int(h.line.t / 60) + 1)").face(.small).foregroundStyle(pal.faint)
                        Text(h.line.s).face(.body).foregroundStyle(pal.ink).lineSpacing(2).fixedSize(horizontal: false, vertical: true).hebrew().frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .padding(.vertical, 10)
                }.buttonStyle(PressRow())
            }
        }
    }
}

struct SubjectPage: Hashable { let name: String }
struct Moment: Hashable { let lesson: String; let t: Double }

/// One subject: what the next test is about, on one tape, and practice tests in your teacher's style.
struct SubjectView: View {
    let name: String
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var motor = RulerMotor(0, in: 0...1, step: 2, bigStep: 60)
    @State private var open: Exam?

    var body: some View {
        let reel = app.reel(subject: name), marks = TapeMarks(reel, app)
        let mine = app.exams.filter { $0.subject == name }, all = app.tapes.of(name)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Subjects.name(name)).face(.number(64)).lineLimit(1).minimumScaleFactor(0.5).padding(.leading, -3)
                    Text(app.nextTest(name).map { "Test \(IL.daysFrom($0) > 6 ? "on " : "")\(IL.whenMid($0))." } ?? "No test in the calendar.").face(.body).foregroundStyle(pal.dim).padding(.top, 2)
                }
                .padding(.horizontal, Look.side)
                if reel.length > 30 {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(app.lastTest(name) == nil ? "All of it in" : "Since the last test in").face(.lead, .semibold)
                        BigCount(seconds: max(0, reel.length - motor.value), size: 84).padding(.top, -6).padding(.leading, -3)
                    }
                    .padding(.horizontal, Look.side).padding(.top, 30)
                    TapeRuler(reel: reel, marks: marks, motor: motor)
                    TapeButtons(reel: reel, motor: motor).padding(.horizontal, Look.side).padding(.top, 6)
                }
                VStack(alignment: .leading, spacing: 36) {
                    if reel.length > 30 || !mine.isEmpty { practice(mine, enough: reel.length > 240) }
                    if !all.isEmpty {
                        Part(title: "Lessons") { ForEach(all) { l in LessonRow(lesson: l, minutes: app.short(l).reduce(0) { $0 + $1.upperBound - $1.lowerBound } / 60, byDate: true) } }
                    }
                }
                .padding(.horizontal, Look.side).padding(.top, 34)
            }
            .padding(.bottom, 60)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(pal.ink)
        .background(pal.bg.ignoresSafeArea())
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $open) { ExamView(exam: $0).environment(app).environment(\.pal, pal) }
        .task {
            guard app.demo, UserDefaults.standard.string(forKey: "sheet") == "exam" else { return }
            try? await Task.sleep(nanoseconds: 800_000_000)
            open = mine.first
        }
    }

    private func practice(_ mine: [Exam], enough: Bool) -> some View {
        Part(title: "Practice tests") {
            if mine.isEmpty { Text("Like your teacher’s own: from what was said in class, at that level, with full solutions.").face(.body).foregroundStyle(pal.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.bottom, 14) }
            ForEach(mine) { e in
                Button { open = e } label: { ValueLine(label: "\u{2068}\(e.title)\u{2069}", value: "\(e.questions.count) questions, \(e.minutes) min") }.buttonStyle(PressRow())
                    .contextMenu { Button("Delete", role: .destructive) { app.removeExam(e) } }
            }
            Button { Task { if let e = await app.writeExam(name) { Buzz.done(); open = e } } } label: {
                if app.writing == name { HStack(spacing: 12) { ProgressView().tint(pal.bg); Text("Writing it, about a minute") } } else { Text(mine.isEmpty ? "Write me a test" : "Write another one") }
            }
            .buttonStyle(MainButton()).disabled(app.writing != nil || !enough).padding(.top, mine.isEmpty ? 0 : 10)
            if let t = app.brainTrouble { Text(t).face(.small).foregroundStyle(pal.dim).padding(.top, 10).fixedSize(horizontal: false, vertical: true) }
        }
    }
}
