import SwiftUI

/// One lesson: the short version, the whole of it folded out, homework, key points, every word.
struct LessonView: View {
    let id: String
    var from: Double? = nil // opened at this second (search, a key point)
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var whole = UserDefaults.standard.bool(forKey: "whole")
    @State private var hand: (a: Double, b: Double)?
    @State private var motor = RulerMotor(0, in: 0...1, step: 2, bigStep: 60)
    @State private var current = -1
    @State private var follow = false
    @State private var touched = Date.distantPast
    private var big: CGFloat { min(132, (UIScreen.main.bounds.width - 2 * Look.side) / 3) }

    var body: some View {
        if let l = app.tapes.all[id], !l.gone { page(l) } else { Color.clear.onAppear { dismiss() } }
    }

    private func page(_ l: Lesson) -> some View {
        let short = app.reel(l), reel = whole ? app.reel(l, whole: true) : short
        let lines = app.tapes.lines(id), marks = TapeMarks(l, short: short)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(l.name), \(IL.whenMid(l.dk)) at \(IL.hhmm(l.start))").face(.lead, .medium).foregroundStyle(pal.dim).fixedSize(horizontal: false, vertical: true)
                        HStack(alignment: .lastTextBaseline, spacing: 0) {
                            BigCount(seconds: max(0, reel.length - motor.value), size: big).padding(.leading, -big * 0.045)
                            Spacer(minLength: 8)
                            choice(l)
                        }
                        .padding(.vertical, -4)
                        if !l.title.isEmpty { Text("\u{2068}\(l.title)\u{2069}").face(.lead, .semibold).fixedSize(horizontal: false, vertical: true).padding(.bottom, 4) }
                        Group {
                            if let w = Words.at(lines, reel.spot(motor.value)?.t ?? 0), motor.value > 0.5 {
                                Text(w.s).face(.body).foregroundStyle(pal.ink).lineSpacing(2).lineLimit(3).hebrew().frame(maxWidth: .infinity, alignment: .trailing).id(w.t).transition(.blurReplace)
                            } else {
                                Text(note(l, lines)).face(.body).foregroundStyle(pal.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .frame(minHeight: 66, alignment: .top)
                    }
                    .padding(.horizontal, Look.side)
                    TapeRuler(reel: reel, marks: marks, open: whole, hand: hand, motor: motor).padding(.top, 4)
                    TapeButtons(reel: reel, motor: motor).padding(.horizontal, Look.side).padding(.top, 6)
                    VStack(alignment: .leading, spacing: 36) {
                        if let n = l.notes, !n.homework.isEmpty || !n.tests.isEmpty { VStack(alignment: .leading, spacing: 0) { AskLines(lesson: l) } }
                        points(l, lines, reel)
                        words(lines, reel, l)
                    }
                    .padding(.horizontal, Look.side).padding(.top, 30)
                }
                .padding(.bottom, 60)
            }
            .scrollIndicators(.hidden)
            .onScrollPhaseChange { _, p in if p == .interacting { touched = Date() } }
            .onChange(of: current) { _, i in
                guard follow, app.deck.playing, Date().timeIntervalSince(touched) > 4, i >= 0 else { return }
                withAnimation(.easeInOut(duration: 0.45)) { proxy.scrollTo(i, anchor: UnitPoint(x: 0.5, y: 0.38)) }
            }
            .task {
                // for testing: -part points|words
                guard app.demo, let s = UserDefaults.standard.string(forKey: "part") else { return }
                try? await Task.sleep(nanoseconds: 700_000_000)
                proxy.scrollTo(s, anchor: .top)
            }
        }
        .foregroundStyle(pal.ink)
        .background(pal.bg.ignoresSafeArea())
        .toolbar { ToolbarItem(placement: .topBarTrailing) { menu(l, lines) } }
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .task { await app.tapes.fetchLines(id) }
        .onAppear { if let from { open(at: from, l) } }
        .background {
            // which line is being said
            TimelineView(.periodic(from: .now, by: 0.25)) { t in
                Color.clear.onChange(of: t.date) {
                    guard app.deck.isOn(reel.key), let s = reel.spot(app.deck.now), let w = Words.at(lines, s.t), let i = lines.firstIndex(of: w), i != current else { return }
                    current = i
                }
            }
        }
    }

    private func note(_ l: Lesson, _ lines: [Line]) -> String {
        if app.reading.contains(id) { return "Claude is reading it. Homework and key points show up here." }
        if lines.isEmpty { return l.state == .taped ? "Writing down the words." : "The words are in your account. They load when you’re online." }
        if !app.tapes.here.contains(id) { return "The sound is on the phone that taped it. The words are here." }
        return whole ? "All of it. What’s in the short version is bright." : "The \(max(1, Int((l.seconds / 60).rounded()))) minutes, cut down to what counts."
    }

    /// Short or whole: the tape folds.
    private func choice(_ l: Lesson) -> some View {
        HStack(spacing: 4) {
            ForEach([false, true], id: \.self) { w in
                Button { if whole != w { fold(w, l) } } label: {
                    Text(w ? "Whole" : "Short").face(.body, whole == w ? .semibold : .regular).foregroundStyle(whole == w ? pal.ink : pal.faint)
                        .frame(minWidth: 52, minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(Press()).accessibilityAddTraits(whole == w ? .isSelected : [])
            }
        }
        .padding(.trailing, -4)
    }
    private func fold(_ w: Bool, _ l: Lesson) {
        Buzz.firm()
        let short = app.reel(l), all = app.reel(l, whole: true), old = whole ? all : short, new = w ? all : short
        let t = old.spot(motor.value)?.t ?? 0
        hand = (short.place(id, t) ?? 0, t)
        app.deck.load(new, at: new.place(id, t) ?? 0)
        withAnimation(.spring(duration: 0.75, bounce: 0.1)) { whole = w }
    }

    @ViewBuilder private func points(_ l: Lesson, _ lines: [Line], _ reel: Reel) -> some View {
        if let p = l.notes?.points, !p.isEmpty {
            Part(title: "Key points") {
                ForEach(Array(p.enumerated()), id: \.offset) { _, x in
                    Button { if let t = x.t { hear(t, reel, l) } } label: {
                        Text(x.text).face(.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true).foregroundStyle(pal.ink)
                            .hebrew().frame(maxWidth: .infinity, minHeight: 48, alignment: .trailing).padding(.vertical, 4)
                    }
                    .buttonStyle(PressRow()).accessibilityHint("Plays it")
                }
            }
            .id("points")
        } else if let why = app.missed[id], l.notes == nil, !app.reading.contains(id) {
            Part(title: "No key points yet") {
                Text(why).face(.body).foregroundStyle(pal.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                Button("Try again") { Buzz.tap(); app.readNow(id) }.face(.body, .medium).foregroundStyle(pal.ink).frame(minHeight: 52)
            }
        } else if l.notes == nil, !lines.isEmpty {
            let h = Cut.hints(lines, seconds: l.seconds)
            if !h.homework.isEmpty || !h.tests.isEmpty {
                Part(title: "Maybe homework or a test") {
                    ForEach(h.homework + h.tests) { x in
                        Button { hear(x.t, reel, l) } label: {
                            Text(x.s).face(.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true).foregroundStyle(pal.ink).hebrew().frame(maxWidth: .infinity, minHeight: 48, alignment: .trailing)
                        }.buttonStyle(PressRow()).accessibilityHint("Plays it")
                    }
                }
            }
        }
    }

    /// Every sentence, like song lyrics: the one being said is white, tap one to hear it.
    @ViewBuilder private func words(_ lines: [Line], _ reel: Reel, _ l: Lesson) -> some View {
        if !lines.isEmpty {
            let on = app.deck.isOn(reel.key) && (app.deck.playing || app.deck.now > 0.5)
            Part(title: whole ? "Every word" : "In the teacher’s words") {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, w in
                        if whole || reel.has(id, (w.t + w.e) / 2) {
                            let me = on && i == current
                            Button { hear(w.t, reel, l) } label: {
                                Text(w.s).face(.lead).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                                    .foregroundStyle(me || !on ? pal.ink : pal.ink.opacity(0.34))
                                    .hebrew().frame(maxWidth: .infinity, alignment: .trailing)
                                    .padding(.vertical, 7).padding(.top, gap(lines, i, reel) ? 20 : 0)
                                    .animation(.easeOut(duration: 0.25), value: me)
                            }
                            .buttonStyle(PressRow()).id(i)
                        }
                    }
                }
            }
            .id("words")
            .onGeometryChange(for: Bool.self) { $0.frame(in: .global).minY < UIScreen.main.bounds.height * 0.45 } action: { follow = $0 }
        }
    }
    private func gap(_ l: [Line], _ i: Int, _ r: Reel) -> Bool { i > 0 && (whole ? l[i].t - l[i - 1].e > 6 : !r.has(id, (l[i - 1].t + l[i - 1].e) / 2)) }

    private func hear(_ t: Double, _ reel: Reel, _ l: Lesson) {
        Buzz.tap()
        touched = .distantPast
        // it isn't in the short version: fold the whole lesson out to play it
        if !whole, !reel.has(id, t + 0.5) { fold(true, l); app.deck.seek(t); motor.glide(to: t) }
        else { let u = reel.place(id, t) ?? 0; app.deck.load(reel, at: u); motor.glide(to: u) }
        app.deck.play()
    }
    private func open(at t: Double, _ l: Lesson) {
        let r = app.reel(l)
        if r.has(id, t + 0.5) { app.deck.load(r, at: r.place(id, t) ?? 0) } else { whole = true; let a = app.reel(l, whole: true); app.deck.load(a, at: t) }
        app.deck.play()
    }

    private func menu(_ l: Lesson, _ lines: [Line]) -> some View {
        Menu {
            Menu("Subject") { ForEach(app.subjects, id: \.self) { s in Button { app.rename(id, s) } label: { if s == l.subject { Label(Subjects.name(s), systemImage: "checkmark") } else { Text(Subjects.name(s)) } } } }
            if !lines.isEmpty { ShareLink("Share the words", item: lines.map(\.s).joined(separator: "\n")) }
            if app.tapes.here.contains(id), !app.demo { ShareLink("Share the sound", item: app.tapes.sound(id)) }
            Button("Delete", role: .destructive) { app.remove(id); dismiss() }
        } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("More")
    }
}
