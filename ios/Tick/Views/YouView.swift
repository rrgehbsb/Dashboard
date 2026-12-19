import SwiftUI

/// You (behind the round letter): who you are, where your day comes from, and the few
/// things you set yourself.
struct YouView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var editName = false
    @State private var nameText = ""
    @State private var routineEdit: Routine? = nil
    @State private var notify = Trips.notificationsOn
    @State private var groupsOpen = false

    var body: some View {
        let s = app.schoolSettings
        let c = app.commute
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Button { app.youOpen = false } label: {
                    Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold)).foregroundStyle(pal.ink).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .padding(.leading, -12)
                .accessibilityLabel("Back")

                Button { nameText = app.name == "You" ? "" : app.name; editName = true } label: {
                    HStack(spacing: 14) {
                        Text(String(app.name.prefix(1)).uppercased()).font(.syne(24)).foregroundStyle(pal.ink)
                            .frame(width: 56, height: 56)
                            .overlay(Circle().strokeBorder(pal.ink, lineWidth: 2))
                        VStack(alignment: .leading, spacing: 4) {
                            BigSentence(text: app.name, size: 34, color: UIColor(pal.ink))
                            Text(classLine(s)).font(.geist(14)).foregroundStyle(pal.sub).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                .accessibilityHint("Change your name")

                Text("Where your day comes from").font(.geist(13)).foregroundStyle(pal.faint).padding(.top, 26)
                (Text("Your ") + Text("school timetable").foregroundStyle(pal.ink).fontWeight(.semibold) + Text(" and ")
                 + Text("tests").foregroundStyle(pal.ink).fontWeight(.semibold) + Text(" come from the school site by themselves. ")
                 + Text("Buses and trains").foregroundStyle(pal.ink).fontWeight(.semibold) + Text(" come from the national timetable, with live delays. ")
                 + Text("Your routine").foregroundStyle(pal.ink).fontWeight(.semibold) + Text(" is what you set below. Everything else is what you add."))
                    .font(.geist(15)).foregroundStyle(pal.sub).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)

                // School
                GroupHead(title: "School").padding(.top, 26)
                Menu {
                    ForEach(app.school.classes, id: \.id) { cl in
                        Button(cl.name) { var n = s; n.cls = cl.id; n.mine = []; app.setSchoolSettings(n) }
                    }
                } label: { valueRow("Your class", value: s.cls.map { id in "\u{2068}" + (app.school.classes.first { $0.id == id }?.name ?? id) + "\u{2069}" } ?? "Pick") }
                .buttonStyle(.plain)
                groups(s)
                StepRow(label: "I can arrive late, up to", note: "If your class comes from another city. Buses within this count as on time.",
                        value: s.lateMin, unit: "min", range: 0...30, step: 5) { v in var n = s; n.lateMin = v; app.setSchoolSettings(n) }
                if s.lateMin > 0 {
                    SwitchRow(label: "Only on days that start at 07:45", isOn: !s.lateAll) { v in var n = s; n.lateAll = !v; app.setSchoolSettings(n) }
                }
                HStack {
                    Text("Timetable").font(.geist(16)).foregroundStyle(pal.ink)
                    Spacer()
                    Text(checked).font(.geist(14)).foregroundStyle(pal.sub)
                }
                .frame(minHeight: 52)
                .overlay(alignment: .bottom) { Hairline() }

                // Getting there
                GroupHead(title: "Getting there").padding(.top, 26)
                NavigationLink {
                    StopPicker().environment(app).environment(\.pal, pal).toolbar(.visible, for: .navigationBar)
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your bus stop").font(.geist(16)).foregroundStyle(pal.ink)
                            Text(c.stop.map { "\(app.transit.stopName($0)) · bus \(c.lines.joined(separator: ", "))" } ?? (c.setup ? "No bus: you walk or get a ride" : "Not set yet"))
                                .font(.geist(13)).foregroundStyle(pal.faint).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Text(c.stop == nil ? "Pick" : "Change").font(.geist(14)).foregroundStyle(c.stop == nil ? Palette.accent : pal.sub)
                    }
                    .padding(.vertical, 8).frame(minHeight: 56).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) { Hairline() }
                if c.stop != nil { lines(c) }
                StepRow(label: "Walk to the stop", value: c.walk1, unit: "min", range: 1...20) { v in var n = c; n.walk1 = v; app.setCommute(n) }
                StepRow(label: "Time on the platform before the train", value: c.buffer, unit: "min", range: 0...15) { v in var n = c; n.buffer = v; app.setCommute(n) }

                // Routine
                GroupHead(title: "Your routine").padding(.top, 26)
                ForEach(app.routine) { r in routineRow(r) }
                Button { routineEdit = Routine() } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus").font(.system(size: 17, weight: .bold))
                        Text("Add something that repeats").font(.geist(16))
                    }
                    .foregroundStyle(pal.faint)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                // Studying
                GroupHead(title: "Studying").padding(.top, 22)
                StepRow(label: "Study time for each test", note: "Split over the three days before it", value: app.studyHours, unit: "h", range: 1...12) { app.setStudyHours($0) }
                SwitchRow(label: "Study before hobbies", note: app.studyFirst ? "Your routine comes after studying" : "Studying comes after your routine", isOn: app.studyFirst) { app.setStudyFirst($0) }

                // Look and reminders
                GroupHead(title: "Look and reminders").padding(.top, 22)
                Button { withAnimation(.easeOut(duration: 0.25)) { app.light.toggle() } } label: {
                    HStack {
                        Text("Dark or light").font(.geist(16)).foregroundStyle(pal.ink)
                        Spacer()
                        Text(app.light ? "Light" : "Dark").font(.geist(14)).foregroundStyle(pal.sub)
                    }
                    .frame(minHeight: 52).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) { Hairline() }
                SwitchRow(label: "Remind me before I leave", note: "10 minutes before, and a countdown on the lock screen", isOn: notify) { v in
                    notify = v; Trips.notificationsOn = v
                    if v { Task { await Trips.askPermission() } }
                    app.refreshTrips()
                }

                // Account
                GroupHead(title: "Account").padding(.top, 22)
                Text(app.supa.session?.email ?? (app.demo ? "Demo (nothing is saved)" : "")).font(.geist(15)).foregroundStyle(pal.sub).padding(.top, 10)
                SmallLink(title: "Sign out") { app.youOpen = false; app.signOut() }
                Text("Tick \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""). Timetables come from the Ministry of Transport and your school’s website.")
                    .font(.geist(13)).foregroundStyle(pal.faint).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            }
            .padding(.horizontal, 24).padding(.top, 6).padding(.bottom, 40)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(pal.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .bottom) { UndoBar().padding(.bottom, 8) }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: app.undo?.id)
        .sheet(item: $routineEdit) { r in
            RoutineSheet(start: r).environment(app).environment(\.pal, pal).tickSheet(pal)
        }
        .alert("Your name", isPresented: $editName) {
            TextField("First name", text: $nameText)
            Button("Save") {
                let n = nameText.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { app.setName(n) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .task { await app.school.loadClasses() }
    }

    private func classLine(_ s: School.Settings) -> String {
        guard let id = s.cls else { return "No class picked yet" }
        let name = app.school.classes.first { $0.id == id }?.name ?? id
        return "Class \u{2068}\(name)\u{2069} · Handasaim, Herzliya"
    }

    private var checked: String {
        guard let at = app.school.fetchedAt else { return app.schoolSettings.cls == nil ? "Pick your class" : "Not checked yet" }
        let m = Int(Date().timeIntervalSince(at) / 60)
        return m < 1 ? "Checked just now" : m < 60 ? "Checked \(m) min ago" : m < 1440 ? "Checked \(m / 60) h ago" : "Checked \(m / 1440) days ago"
    }

    private func valueRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label).font(.geist(16)).foregroundStyle(pal.ink)
            Spacer()
            Text(value).font(.geist(15, .medium)).foregroundStyle(value == "Pick" ? Palette.accent : pal.sub)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(pal.faint)
        }
        .frame(minHeight: 52).contentShape(Rectangle())
        .overlay(alignment: .bottom) { Hairline() }
    }

    @ViewBuilder
    private func groups(_ s: School.Settings) -> some View {
        let groups = app.school.groupSubjects
        if s.cls != nil && !groups.isEmpty {
            let picked = groups.filter { g in s.mine.contains { School.norm($0.split(separator: "|").first.map(String.init) ?? $0) == g } }
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(.easeOut(duration: 0.2)) { groupsOpen.toggle() } } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your groups").font(.geist(16)).foregroundStyle(pal.ink)
                            Text(picked.isEmpty ? "Some lessons split into groups. Tick yours, so your day starts and ends at the right time."
                                 : picked.map { "\u{2068}" + Subjects.name($0) + "\u{2069}" }.joined(separator: ", "))
                                .font(.geist(13)).foregroundStyle(pal.faint).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Text(groupsOpen ? "Done" : picked.isEmpty ? "Pick" : "Change").font(.geist(14)).foregroundStyle(picked.isEmpty && !groupsOpen ? Palette.accent : pal.sub)
                    }
                    .padding(.vertical, 8).frame(minHeight: 56).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if groupsOpen { ForEach(groups, id: \.self) { g in
                    let on = s.mine.contains { School.norm($0.split(separator: "|").first.map(String.init) ?? $0) == g }
                    Button {
                        var n = s
                        if on { n.mine.removeAll { School.norm($0.split(separator: "|").first.map(String.init) ?? $0) == g } } else { n.mine.append(g) }
                        app.setSchoolSettings(n)
                    } label: {
                        HStack(spacing: 12) {
                            Checkbox(done: on)
                            Text(Subjects.name(g) == g ? g : "\(Subjects.name(g)) · \(g)").font(.geist(16)).foregroundStyle(pal.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } }
            }
            .padding(.bottom, groupsOpen ? 8 : 0)
            .overlay(alignment: .bottom) { Hairline() }
        }
    }

    private func lines(_ c: CommuteCfg) -> some View {
        HStack(spacing: 8) {
            Text("Lines").font(.geist(16)).foregroundStyle(pal.ink)
            Spacer()
            ForEach(["71", "72", "73", "74"], id: \.self) { l in
                let on = c.lines.contains(l)
                Button {
                    var n = c
                    if on { if n.lines.count > 1 { n.lines.removeAll { $0 == l } } } else { n.lines.append(l) }
                    app.setCommute(n)
                } label: {
                    Text(l).font(.mono(15, .semibold)).foregroundStyle(on ? Color(hex: 0x111111) : pal.sub)
                        .frame(width: 44, height: 40)
                        .background(on ? Palette.accent : .clear, in: Circle())
                        .overlay(Circle().strokeBorder(on ? .clear : pal.line, lineWidth: 1.5))
                }
                .buttonStyle(PressScale())
                .accessibilityLabel("Line \(l)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(minHeight: 56)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func routineRow(_ r: Routine) -> some View {
        HStack(spacing: 12) {
            Button { routineEdit = r } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.name).font(.geist(16)).foregroundStyle(r.on ? pal.ink : pal.faint)
                    Text(r.on ? r.whenText : "Paused · \(r.whenText)").font(.geist(13)).foregroundStyle(pal.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Change it")
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.easeOut(duration: 0.2)) { app.toggleRoutine(r) }
            } label: {
                Capsule().fill(r.on ? Palette.accent : pal.future)
                    .frame(width: 52, height: 32)
                    .overlay(alignment: r.on ? .trailing : .leading) { Circle().fill(.white).frame(width: 26, height: 26).padding(3) }
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(r.name)
            .accessibilityValue(r.on ? "On" : "Paused")
        }
        .padding(.vertical, 7)
        .frame(minHeight: 58)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// Add or change something that repeats: a name, the days, from and to.
struct RoutineSheet: View {
    let start: Routine
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var r = Routine()
    @State private var loaded = false
    @FocusState private var focused: Bool

    var body: some View {
        let isNew = !app.routine.contains { $0.id == start.id }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BigSentence(text: isNew ? "Something that repeats" : r.name, size: 30, color: UIColor(pal.ink)).padding(.top, 26)
                Text("Practice, a club, the gym. It shows in your day, and studying is planned around it.")
                    .font(.geist(15)).foregroundStyle(pal.sub).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                TextField("", text: $r.name, prompt: Text("Volleyball practice").foregroundStyle(pal.faint))
                    .font(.geist(20, .medium)).foregroundStyle(pal.ink)
                    .focused($focused)
                    .padding(.vertical, 8)
                    .overlay(alignment: .bottom) { Rectangle().fill(r.name.isEmpty ? pal.line : Palette.accent).frame(height: 2) }
                    .padding(.top, 18)
                Text("Days").font(.geist(13)).foregroundStyle(pal.faint).padding(.top, 20)
                HStack(spacing: 6) {
                    ForEach(0..<7, id: \.self) { d in
                        let on = r.days.contains(d)
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            if on { r.days.removeAll { $0 == d } } else { r.days.append(d); r.days.sort() }
                        } label: {
                            Text(String(IL.dayShort[d].prefix(2))).font(.geist(14, .semibold))
                                .foregroundStyle(on ? Color(hex: 0x111111) : pal.ink)
                                .frame(width: 44, height: 44)
                                .background(on ? Palette.accent : .clear, in: Circle())
                                .overlay(Circle().strokeBorder(on ? .clear : pal.future, lineWidth: 1.5))
                        }
                        .buttonStyle(PressScale())
                        .accessibilityLabel(IL.dayLong[d])
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.top, 8)
                timeRow("From", r.start) { r.start = $0; if r.end <= $0 { r.end = $0 + 60 } }.padding(.top, 14)
                timeRow("Until", r.end) { r.end = max(r.start + 15, $0) }
                HStack(spacing: 22) {
                    BigLinkButton(title: "Save") {
                        var n = r
                        n.name = n.name.trimmingCharacters(in: .whitespaces)
                        guard !n.name.isEmpty, !n.days.isEmpty else { return }
                        app.saveRoutine(n)
                        dismiss()
                    }
                    .opacity(r.name.trimmingCharacters(in: .whitespaces).isEmpty || r.days.isEmpty ? 0.4 : 1)
                    if !isNew {
                        SmallLink(title: "Remove") { app.removeRoutine(start); dismiss() }
                    }
                }
                .padding(.top, 22)
            }
            .padding(.horizontal, 24).padding(.bottom, 30)
        }
        .presentationDetents([.large])
        .onAppear {
            guard !loaded else { return }
            loaded = true
            r = start
            if start.name.isEmpty { focused = true }
        }
    }

    private func timeRow(_ label: String, _ v: Int, set: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.geist(16)).foregroundStyle(pal.ink).frame(maxWidth: .infinity, alignment: .leading)
            ForEach([("minus", -15), ("plus", 15)], id: \.0) { icon, d in
                if icon == "plus" { Text(IL.hhmm(v)).font(.mono(17)).foregroundStyle(pal.ink).frame(minWidth: 60) }
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    set(max(5 * 60, min(23 * 60 + 45, v + d)))
                } label: {
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(pal.ink)
                        .frame(width: 40, height: 40).overlay(Circle().strokeBorder(pal.future, lineWidth: 1.5))
                        .frame(width: 44, height: 44).contentShape(Circle())
                }
                .buttonStyle(PressScale())
                .accessibilityLabel(icon == "plus" ? "Later" : "Earlier")
            }
        }
        .frame(minHeight: 60)
        .overlay(alignment: .bottom) { Hairline() }
    }
}
