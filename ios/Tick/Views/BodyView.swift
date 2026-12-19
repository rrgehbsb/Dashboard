import SwiftUI

/// Gym & food: today's workout (one tap per set, a rest timer), and what you ate.
struct BodyView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var tab = UserDefaults.standard.string(forKey: "bodyTab") == "food" ? 1 : 0
    @State private var picked: String? = nil
    @State private var restEnd: Date? = nil
    @State private var edit: EditSet? = nil
    @State private var workoutEdit: WorkoutEdit? = nil
    @State private var foodText = ""
    @State private var foodNote = ""
    @State private var foodBusy = false
    @State private var targets = false
    @FocusState private var foodFocus: Bool

    struct EditSet: Identifiable { let ex: BodyKit.Exercise; let i: Int; let w: BodyKit.Workout; var id: String { ex.id + "\(i)" } }
    struct WorkoutEdit: Identifiable { let id: String?; var key: String { id ?? "new" } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageHeader(title: tab == 0 ? "Gym" : "Food").padding(.top, 8)
                HStack(spacing: 22) {
                    ForEach(["Gym", "Food"].indices, id: \.self) { i in
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(.easeOut(duration: 0.2)) { tab = i }
                        } label: {
                            Text(["Gym", "Food"][i]).font(.geist(17, .semibold)).foregroundStyle(tab == i ? pal.ink : pal.faint)
                                .frame(minHeight: 44)
                                .overlay(alignment: .bottom) { Rectangle().fill(tab == i ? Palette.accent : .clear).frame(height: 3) }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(tab == i ? .isSelected : [])
                    }
                    Spacer()
                }
                .overlay(alignment: .bottom) { Hairline() }
                .padding(.top, 14)
                if tab == 0 { gym } else { food }
            }
            .padding(.horizontal, 24).padding(.bottom, restEnd != nil ? 90 : 30)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .overlay(alignment: .bottom) { if tab == 0 { restBar } }
        .sheet(item: $edit) { e in
            SetEditor(ex: e.ex, i: e.i, w: e.w).environment(app).environment(\.pal, pal).tickSheet(pal)
        }
        .sheet(item: $workoutEdit) { w in
            WorkoutEditor(id: w.id).environment(app).environment(\.pal, pal).tickSheet(pal)
        }
        .sheet(isPresented: $targets) {
            FoodTargets().environment(app).environment(\.pal, pal).tickSheet(pal)
        }
        .onChange(of: tab) { _, v in UserDefaults.standard.set(v == 1 ? "food" : "gym", forKey: "bodyTab") }
    }

    // MARK: gym

    @ViewBuilder
    private var gym: some View {
        if let w = app.currentWorkout(picked: picked) {
            let sk = app.sessionKey(w)
            let total = w.exercises.reduce(0) { $0 + $1.sets }
            let done = w.exercises.reduce(0) { n, ex in n + (0..<ex.sets).filter { app.setCell(ex, $0, in: sk) != nil }.count }
            VStack(alignment: .leading, spacing: 0) {
                if app.gymPaused {
                    Text("You’re on a break from the gym. Your plan and records are saved, and anything you log still counts.")
                        .font(.geist(14)).foregroundStyle(pal.sub).lineSpacing(2).padding(.top, 16)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(alignment: .firstTextBaseline) {
                    Menu {
                        ForEach(app.workouts) { o in Button(o.name) { picked = o.id } }
                        Divider()
                        Button("Change this workout", systemImage: "pencil") { workoutEdit = WorkoutEdit(id: w.id) }
                        Button("New workout", systemImage: "plus") { workoutEdit = WorkoutEdit(id: nil) }
                    } label: {
                        HStack(spacing: 6) {
                            Text(w.name).font(.geist(20, .semibold)).foregroundStyle(pal.ink).multilineTextAlignment(.leading)
                            Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(pal.faint)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text("\(done) of \(total) sets").font(.geist(14)).foregroundStyle(pal.faint)
                }
                .padding(.top, app.gymPaused ? 10 : 14)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(pal.track)
                        Capsule().fill(Palette.accent).frame(width: g.size.width * CGFloat(done) / CGFloat(max(1, total)))
                    }
                }
                .frame(height: 4)
                .animation(.easeOut(duration: 0.3), value: done)
                ForEach(w.exercises) { ex in exercise(ex, w: w, sk: sk) }
                if sk != IL.today {
                    Text("Adding to your \(IL.dayLong[IL.weekday(sk)]) session.").font(.geist(13)).foregroundStyle(pal.faint).padding(.top, 10)
                }
                let rec = app.records()
                if !rec.isEmpty {
                    Text("Your records").font(.geist(13)).foregroundStyle(pal.faint).padding(.top, 18)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(rec, id: \.name) { r in
                            (Text(r.name + " ").foregroundStyle(pal.ink) + Text(r.best).fontWeight(.semibold).foregroundStyle(pal.ink)
                             + Text(" · " + r.from).foregroundStyle(pal.faint))
                                .font(.geist(15)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, 6)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                BigSentence(text: "No workout yet.", size: 34, color: UIColor(pal.ink)).padding(.top, 22)
                Text("Type your workout once, one exercise a line, like “Bench press 3x8 60kg”. Then each set is one tap.")
                    .font(.geist(16)).foregroundStyle(pal.sub).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                BigLinkButton(title: "Make a workout") { workoutEdit = WorkoutEdit(id: nil) }.padding(.top, 14)
            }
        }
    }

    private func exercise(_ ex: BodyKit.Exercise, w: BodyKit.Workout, sk: String) -> some View {
        let plan = app.plan(ex, sk: sk)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(ex.name).font(.geist(17, .semibold)).foregroundStyle(pal.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Text(app.lastText(ex, sk: sk)).font(.geist(13)).foregroundStyle(pal.faint).multilineTextAlignment(.trailing)
            }
            HStack(spacing: 8) {
                ForEach(0..<ex.sets, id: \.self) { i in
                    let cell = app.setCell(ex, i, in: sk)
                    let target = BodyKit.SetVal(w: plan.w, r: Double(plan.r))
                    let v = cell.flatMap { BodyKit.parseSet($0) }
                    let label = v.map { BodyKit.label(ex, $0) } ?? BodyKit.label(ex, target)
                    let on = cell != nil
                    Button {
                        if on { app.logSet(ex, i, in: w, text: nil); return }
                        // same as the set before it, else the plan
                        let prev = (0..<i).reversed().compactMap { app.setCell(ex, $0, in: sk).flatMap { BodyKit.parseSet($0) } }.first
                        app.logSet(ex, i, in: w, text: BodyKit.text(ex, prev ?? target))
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        withAnimation(.easeOut(duration: 0.3)) { restEnd = Date().addingTimeInterval(90) }
                    } label: {
                        Text(on ? "✓ " + label : label).font(.mono(15)).foregroundStyle(on ? Color(hex: 0x111111) : pal.ink)
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity).frame(height: 52)
                            .background(on ? Palette.accent : .clear, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(on ? Palette.accent : pal.line, lineWidth: 1.5))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScale())
                    .contextMenu {
                        Button("Change weight or reps", systemImage: "slider.horizontal.3") { edit = EditSet(ex: ex, i: i, w: w) }
                        if on { Button("Clear this set", systemImage: "xmark") { app.logSet(ex, i, in: w, text: nil) } }
                    }
                    .accessibilityLabel("\(ex.name) set \(i + 1)" + (on ? ", logged \(label)" : ", tap to log \(label)"))
                    .accessibilityHint("Press and hold to change the weight or reps")
                }
            }
            .padding(.top, 10)
            Text(plan.tip).font(.geist(13)).foregroundStyle(pal.faint).padding(.top, 8).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) { Hairline() }
    }

    @ViewBuilder
    private var restBar: some View {
        if let end = restEnd {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let left = max(0, Int(end.timeIntervalSince(ctx.date).rounded(.up)))
                HStack {
                    Text("Rest").font(.geist(15, .semibold))
                    Spacer()
                    Text(String(format: "%d:%02d", left / 60, left % 60)).font(.mono(22))
                    Spacer()
                    Button { withAnimation { restEnd = nil } } label: {
                        Text("Skip").font(.geist(15, .semibold)).underline().frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(pal.bg)
                .padding(.horizontal, 18)
                .frame(height: 56)
                .background(pal.ink, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 24).padding(.bottom, 12)
                .onChange(of: left) { _, v in
                    if v == 0 {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        withAnimation { restEnd = nil }
                    }
                }
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: food

    private var food: some View {
        let list = app.foodEntries(IL.today)
        let kcal = Int(list.compactMap(\.kcal).reduce(0, +).rounded())
        let prot = Int(list.compactMap(\.protein).reduce(0, +).rounded())
        let t = app.foodTargets
        let favs = app.foodFavourites()
        return VStack(alignment: .leading, spacing: 0) {
            Text("What did you eat?").font(.geist(14)).foregroundStyle(pal.sub).padding(.top, 18)
            HStack(spacing: 10) {
                TextField("", text: $foodText, prompt: Text("2 eggs and toast").foregroundStyle(pal.faint))
                    .font(.geist(20)).foregroundStyle(pal.ink)
                    .focused($foodFocus)
                    .submitLabel(.done)
                    .onSubmit { logFood() }
                    .padding(.vertical, 10)
                if foodBusy { ProgressView().tint(pal.sub) }
                else if !foodText.isEmpty {
                    Button { logFood() } label: { Text("Add").font(.geist(15, .semibold)).foregroundStyle(Palette.accent).frame(minWidth: 44, minHeight: 44) }
                        .buttonStyle(.plain)
                }
            }
            .overlay(alignment: .bottom) { Rectangle().fill(foodFocus ? Palette.accent : pal.line).frame(height: 2) }
            .padding(.top, 6)
            if !foodNote.isEmpty {
                Text(foodNote).font(.geist(13)).foregroundStyle(pal.faint).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
            }

            Button { targets = true } label: {
                VStack(spacing: 12) {
                    bar("Calories", value: kcal, of: t.kcal, unit: "", color: pal.ink)
                    bar("Protein", value: prot, of: t.protein, unit: " g", color: Palette.accent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 18)
            .accessibilityHint("Set your goals")
            if t.kcal == nil && t.protein == nil {
                SmallLink(title: "Set your goals") { targets = true }
            }

            Text("Today").font(.geist(13)).foregroundStyle(pal.faint).padding(.top, 20)
            if list.isEmpty {
                Text("Nothing yet.").font(.geist(16)).foregroundStyle(pal.faint).frame(minHeight: 44)
            }
            ForEach(list) { e in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(IL.hhmm(IL.minutes(Date(timeIntervalSince1970: e.at / 1000)))).font(.mono(13)).foregroundStyle(pal.faint).frame(width: 54, alignment: .leading)
                    Text(e.name).font(.geist(16)).foregroundStyle(pal.ink).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    Text(e.kcal.map { "\(Int($0.rounded()))" } ?? "–").font(.mono(14)).foregroundStyle(pal.sub)
                }
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) { Hairline() }
                .contentShape(Rectangle())
                .contextMenu {
                    Button("Delete", systemImage: "trash", role: .destructive) { app.deleteFood(ids: [e.id], dk: IL.today) }
                }
            }
            if !favs.isEmpty {
                Text("Again?").font(.geist(13)).foregroundStyle(pal.faint).padding(.top, 18)
                FlowRow(spacing: 18) {
                    ForEach(favs) { f in
                        Button { app.eatAgain(f); UIImpactFeedbackGenerator(style: .light).impactOccurred() } label: {
                            Text("+ " + f.name).font(.geist(15, .semibold)).foregroundStyle(pal.ink).underline(color: pal.faint)
                                .frame(minHeight: 40).contentShape(Rectangle())
                        }
                        .buttonStyle(PressScale())
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func bar(_ label: String, value: Int, of target: Int?, unit: String, color: Color) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(label).font(.geist(15)).foregroundStyle(pal.ink)
                Spacer()
                Text(target.map { "\(value.formatted()) of \($0.formatted())\(unit)" } ?? "\(value.formatted())\(unit)").font(.mono(15)).foregroundStyle(pal.sub)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(pal.track)
                    if let target, target > 0 {
                        Capsule().fill(color).frame(width: g.size.width * min(1, CGFloat(value) / CGFloat(target)))
                    }
                }
            }
            .frame(height: 6)
            .animation(.easeOut(duration: 0.4), value: value)
        }
    }

    private func logFood() {
        let t = foodText.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !foodBusy else { return }
        foodBusy = true
        foodNote = ""
        Task {
            foodNote = await app.logFood(t)
            foodBusy = false
            foodText = ""
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}

/// Lays its children out in rows, wrapping onto the next line (never cutting a word).
struct FlowRow: Layout {
    var spacing: CGFloat = 12
    var lineSpacing: CGFloat = 4
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 340
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > w { x = 0; y += line + lineSpacing; line = 0 }
            x += sz.width + spacing; line = max(line, sz.height)
        }
        return CGSize(width: w, height: y + line)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, line: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > b.minX && x + sz.width > b.maxX { x = b.minX; y += line + lineSpacing; line = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; line = max(line, sz.height)
        }
    }
}

/// Press and hold a set: change the weight and reps.
struct SetEditor: View {
    let ex: BodyKit.Exercise
    let i: Int
    let w: BodyKit.Workout
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var weight: Double = 0
    @State private var reps = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BigSentence(text: "\(ex.name), set \(i + 1)", size: 28, color: UIColor(pal.ink)).padding(.top, 26)
            if !ex.bw {
                row("Weight", BodyKit.num(weight) + " " + ex.unit, minus: { weight = max(0, weight - ex.step) }, plus: { weight += ex.step })
            }
            row("Reps", "\(reps)", minus: { reps = max(1, reps - 1) }, plus: { reps += 1 })
            HStack(spacing: 22) {
                BigLinkButton(title: "Save") {
                    app.logSet(ex, i, in: w, text: BodyKit.text(ex, BodyKit.SetVal(w: ex.bw ? nil : weight, r: Double(reps))))
                    dismiss()
                }
                if app.setCell(ex, i, in: app.sessionKey(w)) != nil {
                    SmallLink(title: "Clear this set") { app.logSet(ex, i, in: w, text: nil); dismiss() }
                }
            }
            .padding(.top, 18)
            Spacer()
        }
        .padding(.horizontal, 24)
        .presentationDetents([.medium])
        .onAppear {
            let sk = app.sessionKey(w)
            let p = app.plan(ex, sk: sk)
            let cur = app.setCell(ex, i, in: sk).flatMap { BodyKit.parseSet($0) }
            weight = cur?.w ?? p.w ?? 20
            reps = Int(cur?.r ?? Double(p.r))
        }
    }

    private func row(_ label: String, _ value: String, minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.geist(16)).foregroundStyle(pal.ink).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: minus) {
                Image(systemName: "minus").font(.system(size: 15, weight: .semibold)).foregroundStyle(pal.ink)
                    .frame(width: 40, height: 40).overlay(Circle().strokeBorder(pal.future, lineWidth: 1.5)).frame(width: 44, height: 44)
            }
            .buttonStyle(PressScale()).accessibilityLabel("Less")
            Text(value).font(.mono(17)).foregroundStyle(pal.ink).frame(minWidth: 76)
            Button(action: plus) {
                Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(pal.ink)
                    .frame(width: 40, height: 40).overlay(Circle().strokeBorder(pal.future, lineWidth: 1.5)).frame(width: 44, height: 44)
            }
            .buttonStyle(PressScale()).accessibilityLabel("More")
        }
        .frame(minHeight: 60)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// Type a workout as lines ("Bench press 3x8 60kg"); the app keeps each exercise's history.
struct WorkoutEditor: View {
    let id: String?
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var lines = ""
    @FocusState private var focus: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BigSentence(text: id == nil ? "New workout" : "Change workout", size: 30, color: UIColor(pal.ink)).padding(.top, 26)
                TextField("", text: $name, prompt: Text("Upper body A").foregroundStyle(pal.faint))
                    .font(.geist(20, .medium)).foregroundStyle(pal.ink)
                    .focused($focus, equals: 0)
                    .padding(.vertical, 8)
                    .overlay(alignment: .bottom) { Rectangle().fill(focus == 0 ? Palette.accent : pal.line).frame(height: 2) }
                    .padding(.top, 18)
                Text("One exercise a line: name, sets × reps, weight. Leave the weight out for body weight.")
                    .font(.geist(14)).foregroundStyle(pal.faint).fixedSize(horizontal: false, vertical: true).padding(.top, 18)
                TextField("", text: $lines, prompt: Text("Bench press 3x6-8 80kg\nBarbell row 3x8-10 60kg\nPull-ups 3x6-10").foregroundStyle(pal.faint), axis: .vertical)
                    .font(.mono(16)).foregroundStyle(pal.ink)
                    .lineLimit(6...20)
                    .autocorrectionDisabled()
                    .focused($focus, equals: 1)
                    .padding(.vertical, 8)
                    .overlay(alignment: .bottom) { Rectangle().fill(focus == 1 ? Palette.accent : pal.line).frame(height: 2) }
                    .padding(.top, 8)
                HStack(spacing: 22) {
                    BigLinkButton(title: "Save") {
                        let ls = lines.split(separator: "\n").map(String.init)
                        guard ls.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return }
                        app.saveWorkout(id: id, name: name.trimmingCharacters(in: .whitespaces), lines: ls)
                        dismiss()
                    }
                    if let id { SmallLink(title: "Remove this workout") { app.removeWorkout(id); dismiss() } }
                }
                .padding(.top, 20)
            }
            .padding(.horizontal, 24).padding(.bottom, 30)
        }
        .presentationDetents([.large])
        .onAppear {
            if let id {
                name = app.workouts.first { $0.id == id }?.name ?? ""
                lines = app.workoutLines(id).joined(separator: "\n")
            } else { focus = 0 }
        }
    }
}

/// Calories and protein goals (the website's food "custom" targets).
struct FoodTargets: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var kcal = 2400
    @State private var prot = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BigSentence(text: "Your goals", size: 30, color: UIColor(pal.ink)).padding(.top, 26)
            Text("A day’s calories and protein. The bars fill up as you log food.").font(.geist(15)).foregroundStyle(pal.sub)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            StepRow(label: "Calories", value: kcal, unit: "", range: 1000...5000, step: 100) { kcal = $0 }.padding(.top, 10)
            StepRow(label: "Protein", value: prot, unit: "g", range: 20...300, step: 5) { prot = $0 }
            BigLinkButton(title: "Save") { app.setFoodTargets(kcal: kcal, protein: prot); dismiss() }.padding(.top, 18)
            Spacer()
        }
        .padding(.horizontal, 24)
        .presentationDetents([.medium])
        .onAppear {
            let t = app.foodTargets
            if let k = t.kcal { kcal = k }
            if let p = t.protein { prot = p }
        }
    }
}
