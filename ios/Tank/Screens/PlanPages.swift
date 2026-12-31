import SwiftUI

/// The gym page before there's a plan: pick one, nothing to type.
struct NoPlan: View {
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var split: Split?
    @State private var own = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What do you train?").face(.title).padding(.top, 22).fixedSize(horizontal: false, vertical: true)
            Text("Pick one and untick what you don’t do.").face(.body).foregroundStyle(pal.dim).padding(.top, 6)
            SplitList { s in if let s { split = s } else { own = true } }.padding(.top, 18)
        }
        .sheet(item: $split) { s in
            LiftPicker(split: s) { app.saveWorkouts($0); split = nil }.sheetLook(pal, app)
        }
        .sheet(isPresented: $own) { NavigationStack { PlanPage(root: true) }.sheetLook(pal, app) }
    }
}

struct SplitList: View {
    let pick: (Split?) -> Void
    @Environment(\.pal) private var pal
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Lifts.splits) { s in row(s.name, s.note) { pick(s) } }
            row("My own", "Type it, or paste it from your notes.") { pick(nil) }
        }
    }
    private func row(_ t: String, _ n: String, _ act: @escaping () -> Void) -> some View {
        Button { Buzz.tap(); act() } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(t).face(.lead, .semibold).foregroundStyle(pal.ink)
                Text(n).face(.body).foregroundStyle(pal.dim)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 13)
        }
        .buttonStyle(PressRow())
    }
}

/// A ready plan on its own page: the usual lifts are ticked, and the button is always in view.
struct LiftPicker: View {
    let split: Split
    var note = "Untick what you don’t do. You can change it any time."
    var top: CGFloat = 40
    var back: (() -> Void)? = nil
    let done: ([Workout]) -> Void
    @State private var picked: [String: Set<String>] = [:]
    @State private var open: Set<String> = []
    @Environment(\.pal) private var pal
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let back { StepBack(act: back).padding(.bottom, 22) }
                Text(split.name).face(.title).fixedSize(horizontal: false, vertical: true)
                Text(note).face(.body).foregroundStyle(pal.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(split.days) { d in
                        Part(title: d.name) {
                            ForEach(open.contains(d.id) ? d.on + d.off : d.on, id: \.self) { n in
                                SwitchLine(label: n, on: has(d, n)) { v in
                                    var s = picked[d.id] ?? Set(d.on)
                                    if v { s.insert(n) } else { s.remove(n) }
                                    picked[d.id] = s
                                }
                            }
                            if !open.contains(d.id), !d.off.isEmpty {
                                Button("More") { Buzz.tap(); withAnimation(Look.spring) { _ = open.insert(d.id) } }
                                    .face(.body).foregroundStyle(pal.dim).padding(.leading, 40).frame(minHeight: 48).accessibilityLabel("More lifts for \(d.name)")
                            }
                        }
                    }
                }
                .padding(.top, 24)
            }
            .padding(.horizontal, Look.side).padding(.top, top).padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .safeAreaBar(edge: .bottom) {
            Button("Use this plan") {
                Buzz.done()
                done(split.days.map { d in Workout(name: d.name, lifts: (d.on + d.off).filter { has(d, $0) }.map(Lift.init(typed:))) }.filter { !$0.lifts.isEmpty })
            }
            .buttonStyle(MainButton()).padding(.horizontal, Look.side).padding(.bottom, 8)
            .disabled(split.days.allSatisfy { d in (picked[d.id] ?? Set(d.on)).isEmpty })
        }
    }
    private func has(_ d: Split.Day, _ n: String) -> Bool { (picked[d.id] ?? Set(d.on)).contains(n) }
}

/// Back to the question before (inside one page, so there's nothing to dismiss).
struct StepBack: View {
    let act: () -> Void
    @Environment(\.pal) private var pal
    var body: some View {
        Button { Buzz.tap(); act() } label: { Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).foregroundStyle(pal.ink).frame(width: 44, height: 44) }
            .glassEffect(.regular.interactive(), in: .circle).padding(.leading, -4).accessibilityLabel("Back")
    }
}

// MARK: - changing it

/// All your workouts, in the order they take turns.
struct PlanPage: View {
    var root = false
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var fresh: String?
    @State private var ready = false
    var body: some View {
        List {
            Group {
                VStack(alignment: .leading, spacing: 0) {
                    if !root { BackButton() }
                    Text("My workouts").face(.title).padding(.top, root ? 14 : 22)
                    Text(app.workouts.count > 1 ? "They take turns in this order. Hold one to move it." : "They take turns: after the first comes the second.").face(.body).foregroundStyle(pal.dim).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 12)
                ForEach(app.workouts) { w in
                    NavigationLink(value: w.id) { ValueLine(label: w.name, value: w.lifts.count == 1 ? "1 lift" : "\(w.lifts.count) lifts") }
                        .navigationLinkIndicatorVisibility(.hidden)
                        .swipeActions { Button("Delete", role: .destructive) { withAnimation { app.remove(w) } } }
                }
                .onMove { from, to in var l = app.workouts; l.move(fromOffsets: from, toOffset: to); app.saveWorkouts(l) }
                Button("Add a workout") {
                    let w = Workout(name: "Workout \(app.workouts.count + 1)", lifts: [])
                    app.save(w); fresh = w.id
                }
                .face(.body, .medium).frame(minHeight: 48)
                Button("Pick a ready plan") { ready = true }.face(.body).foregroundStyle(pal.dim).frame(minHeight: 48)
            }
            .listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 0, leading: Look.side, bottom: 0, trailing: Look.side))
        }
        .listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 0)
        .buttonStyle(PressRow())
        .toolbar(.hidden, for: .navigationBar)
        .background(pal == .dark ? Color(white: 0.055) : pal.bg)
        .navigationDestination(for: String.self) { WorkoutPage(id: $0) }
        .navigationDestination(item: $fresh) { WorkoutPage(id: $0, new: true) }
        .navigationDestination(isPresented: $ready) { ReadyPage() }
    }
}

private struct ReadyPage: View {
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var split: Split?
    var body: some View {
        Group {
            if let split {
                LiftPicker(split: split, top: 26, back: { withAnimation(Look.quick) { self.split = nil } }) { new in
                    let old = app.workouts, known = Dictionary(old.flatMap(\.lifts).map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
                    // the same lift keeps its history
                    app.saveWorkouts(new.map { w in var w = w; w.lifts = w.lifts.map { known[$0.name.lowercased()] ?? $0 }; return w })
                    app.offerUndo("New plan") { app.saveWorkouts(old) }
                    dismiss()
                }
            } else {
                PickerPage(title: "Ready plans", note: "This replaces your workouts. What you lifted stays.") { SplitList { s in if let s { withAnimation(Look.quick) { split = s } } else { dismiss() } } }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .background(pal == .dark ? Color(white: 0.055) : pal.bg)
    }
}

/// One workout: its name and its lifts.
private struct WorkoutPage: View {
    let id: String
    var new = false
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var add = ""
    @State private var open: Lift?
    @FocusState private var focus: Field?
    enum Field { case name, add }

    var body: some View {
        let w = app.workouts.first { $0.id == id }
        List {
            Group {
                VStack(alignment: .leading, spacing: 0) {
                    BackButton()
                    TextField("", text: $name, prompt: Text("Name").foregroundStyle(pal.hair)).face(.title).focused($focus, equals: .name).submitLabel(.done).padding(.top, 22)
                        .onSubmit(rename)
                }
                .padding(.bottom, 10)
                ForEach(w?.lifts ?? []) { l in
                    Button { rename(); open = l } label: { ValueLine(label: l.name, value: l.repText) }
                        .swipeActions { Button("Remove", role: .destructive) { withAnimation { take(l) } } }
                }
                .onMove { a, b in guard var w else { return }; w.lifts.move(fromOffsets: a, toOffset: b); app.save(w) }
                VStack(alignment: .leading, spacing: 0) {
                    TextField("", text: $add, prompt: Text("Add a lift").foregroundStyle(pal.faint), axis: .vertical).face(.body).focused($focus, equals: .add).submitLabel(.done).frame(minHeight: 48)
                        .onSubmit { put(add) }
                        .onChange(of: add) { _, t in if t.contains("\n") { put(t) } }
                    ForEach(found) { k in
                        Button { put(k.name) } label: { ValueLine(label: k.name, value: k.gear.name) }
                    }
                    if add.isEmpty, (w?.lifts.count ?? 0) == 0 { Text("Start typing a name, or paste a whole list: one lift on each line, like “Bench press 3x6-8 80kg”.").face(.small).foregroundStyle(pal.faint).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 4) }
                }
                if focus != .add, let w { Button("Delete this workout") { app.remove(w); dismiss() }.face(.body).foregroundStyle(pal.dim).frame(minHeight: 48).padding(.top, 16) }
            }
            .listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 0, leading: Look.side, bottom: 0, trailing: Look.side))
        }
        .listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 0)
        .buttonStyle(PressRow())
        .toolbar(.hidden, for: .navigationBar)
        .background(pal == .dark ? Color(white: 0.055) : pal.bg)
        .navigationDestination(item: $open) { LiftPage(lift: $0) }
        .onAppear { name = w?.name ?? ""; if new, w?.lifts.isEmpty == true { focus = .add } }
        .onDisappear(perform: rename)
        .onChange(of: focus) { a, _ in if a == .name { rename() } }
    }
    private var found: [Known] {
        let q = add.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        let have = Set(app.workouts.first { $0.id == id }?.lifts.map { $0.name.lowercased() } ?? [])
        let words = q.split(separator: " ")
        return Lifts.all.filter { k in !have.contains(k.name.lowercased()) && words.allSatisfy { w in k.name.lowercased().split(whereSeparator: { " -".contains($0) }).contains { $0.hasPrefix(w) } } }.prefix(5).map { $0 }
    }
    private func rename() {
        guard var w = app.workouts.first(where: { $0.id == id }) else { return }
        let n = name.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { name = w.name } else if n != w.name { w.name = n; app.save(w) }
    }
    private func put(_ text: String) {
        guard var w = app.workouts.first(where: { $0.id == id }) else { return }
        // a lift you already do in another workout keeps its history
        let lifts = TankModel.read(text, keep: app.workouts.flatMap(\.lifts)).filter { l in !w.lifts.contains { $0.id == l.id } }
        add = ""
        guard !lifts.isEmpty else { focus = nil; return }
        Buzz.done()
        w.lifts += lifts
        withAnimation(Look.spring) { app.save(w) }
    }
    private func take(_ l: Lift) {
        guard var w = app.workouts.first(where: { $0.id == id }) else { return }
        let before = w
        w.lifts.removeAll { $0.id == l.id }
        app.save(w)
        app.offerUndo("\(l.name) is out") { app.save(before) }
    }
}

private struct LiftPage: View {
    let lift: Lift
    @Environment(\.pal) private var pal
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 0) { BackButton(); LiftBody(id: lift.id) }.padding(.horizontal, Look.side).padding(.top, 26).padding(.bottom, 60) }
            .toolbar(.hidden, for: .navigationBar)
            .background(pal == .dark ? Color(white: 0.055) : pal.bg)
    }
}

// MARK: - one lift

struct LiftSheet: View {
    let lift: Lift
    var body: some View { ScrollView { LiftBody(id: lift.id).padding(.horizontal, Look.side).padding(.top, 24).padding(.bottom, 60) } }
}

/// How it's going, on a ruler you can pull back through every time you did it. Then the plan.
private struct LiftBody: View {
    let id: String
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var motor = RulerMotor(0, in: 0...1, step: 1, bigStep: 1000, snap: 1)

    var body: some View {
        if let l = app.workouts.flatMap(\.lifts).first(where: { $0.id == id }) {
            let past = app.past(id)
            VStack(alignment: .leading, spacing: 0) {
                Text(l.name).face(.title).padding(.top, 22).fixedSize(horizontal: false, vertical: true)
                if !past.isEmpty { story(l, past) }
                Part(title: past.isEmpty ? "" : "The plan") {
                    RulerField(label: "Sets", value: l.sets, range: 1...10, step: 1, big: 5, text: { "\($0)" }) { v in app.change(id) { $0.sets = v } }
                    RulerField(label: "Reps, at least", value: l.lo, range: 1...30, step: 1, big: 5, text: { "\($0)" }) { v in app.change(id) { $0.lo = v; $0.hi = max($0.hi, v) } }
                    RulerField(label: "Reps, at most", note: l.gear == .body ? nil : "Get this many on every set and the weight goes up.", value: l.hi, range: 1...30, step: 1, big: 5, text: { "\($0)" }) { v in app.change(id) { $0.hi = v; $0.lo = min($0.lo, v) } }
                    RulerField(label: "Rest", value: l.rest ?? app.restSeconds, range: 30...300, step: 15, big: 60, text: { IL.clock(Double($0)) }) { v in app.change(id) { $0.rest = v } }
                    Menu {
                        ForEach(Gear.allCases, id: \.self) { g in Button(g.name) { app.change(id) { $0.gear = g } } }
                    } label: { ValueLine(label: "With", value: l.gear.name) }
                    .buttonStyle(PressRow())
                }
                .padding(.top, past.isEmpty ? 0 : 26)
            }
        }
    }
    @ViewBuilder private func story(_ l: Lift, _ past: [Past]) -> some View {
        let i = min(past.count - 1, max(0, Int(motor.value.rounded()))), p = past[i], top = p.top
        let s = past.map { Gym.score($0.top) }, lo = s.min() ?? 0, hi = max(s.max() ?? 1, lo + 0.1)
        Huge(text: Gym.num(top.w ?? top.r), unit: top.w == nil ? "reps" : l.gear == .hands ? "\(l.unit) each" : l.unit, value: top.w ?? top.r).animation(.snappy(duration: 0.18), value: i)
        Text("\(IL.daysFrom(p.dk) > -7 ? IL.when(p.dk) : IL.longDate(p.dk)): \(Gym.list(p.sets.map(\.r))) \(p.sets.count == 1 && p.sets[0].r == 1 ? "rep" : "reps").").face(.body).foregroundStyle(pal.dim).frame(minHeight: 34, alignment: .topLeading).padding(.top, -4)
        GeometryReader { g in
            RulerFace(value: motor.value, perUnit: 13, step: 1, range: 0...Double(past.count - 1), handX: g.size.width - Look.side - 4.5, height: 104, base: 72, hand: false, bars: true,
                      mark: { u in
                          let k = min(past.count - 1, max(0, Int(u))), h = CGFloat((s[k] - lo) / (hi - lo))
                          return Mark(height: 10 + 44 * h, opacity: k == i ? 1 : 0.3)
                      },
                      label: { u in
                          let k = Int(u)
                          guard k < past.count, k == 0 || IL.month(past[k - 1].dk) != IL.month(past[k].dk), past.count - k > 2 || k == 0 else { return nil }
                          return IL.monthShort[IL.month(past[k].dk) - 1]
                      })
                .rulerDrag(motor, perUnit: 13)
        }
        .frame(height: 104).padding(.horizontal, -Look.side)
        .onAppear { motor.range = 0...Double(max(1, past.count - 1)); motor.place(Double(past.count - 1)) }
        .accessibilityElement().accessibilityLabel("Every time you did it").accessibilityValue(IL.longDate(p.dk))
        .accessibilityAdjustableAction { d in motor.glide(to: motor.value.rounded() + (d == .increment ? 1 : -1)) }
    }
}
