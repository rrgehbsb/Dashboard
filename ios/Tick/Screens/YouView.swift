import SwiftUI

/// Everything you set yourself, on one page. The timetable, tests, buses and trains come by themselves.
struct YouView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var notify = Trips.notificationsOn
    @State private var routine: Routine? = nil

    var body: some View {
        let s = app.schoolSettings, c = app.commute
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 40) {
                    TextField("", text: $name, prompt: Text("Your name").foregroundStyle(pal.hair)).face(.number(64))
                        .submitLabel(.done).onSubmit(saveName).padding(.leading, -3)
                        .accessibilityLabel("Your name")
                    Part(title: "School") {
                        NavigationLink { ClassPage() } label: { ValueLine(label: "Class", value: className(s)) }.buttonStyle(PressRow())
                        if s.cls != nil, !app.school.groupSubjects.isEmpty {
                            NavigationLink { GroupsPage() } label: { ValueLine(label: "Groups", value: groups(s)) }.buttonStyle(PressRow())
                        }
                        RulerField(label: "I can come late by", value: s.lateMin, range: 0...30, step: 5, big: 15, text: { $0 == 0 ? "never" : "\($0) min" }) { v in var n = s; n.lateMin = v; app.setSchoolSettings(n) }
                        if s.lateMin > 0 { SwitchLine(label: "Only on 07:45 days", on: !s.lateAll) { v in var n = s; n.lateAll = !v; app.setSchoolSettings(n) } }
                    }
                    Part(title: "Bus") {
                        NavigationLink { StopPage() } label: { ValueLine(label: "Stop", value: c.stop.map { app.transit.stopName($0) } ?? "Pick yours") }.buttonStyle(PressRow())
                        if c.stop != nil { lines(c) }
                        RulerField(label: "Walk to the stop", value: c.walk1, range: 1...20, text: { "\($0) min" }) { v in var n = c; n.walk1 = v; app.setCommute(n) }
                        RulerField(label: "Spare time before the train", value: c.buffer, range: 0...15, text: { "\($0) min" }) { v in var n = c; n.buffer = v; app.setCommute(n) }
                    }
                    Part(title: "Every week") {
                        ForEach(app.routine) { r in
                            HStack(spacing: 0) {
                                Button { Buzz.tap(); withAnimation(Look.spring) { app.toggleRoutine(r) } } label: {
                                    TickMark(done: r.on, size: 18, weight: 2.5, faint: false).opacity(r.on ? 1 : 0.5).frame(width: 40, height: 52, alignment: .leading).contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityLabel(r.name).accessibilityValue(r.on ? "On" : "Off")
                                Button { routine = r } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(r.name).face(.body).foregroundStyle(r.on ? pal.ink : pal.faint)
                                        Text("\(Routine.daysText(r.days)), \(IL.hhmm(r.start)) to \(IL.hhmm(r.end))").face(.small).foregroundStyle(pal.faint)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                                }.buttonStyle(PressRow()).accessibilityHint("Change it")
                            }
                        }
                        Button { routine = Routine() } label: { Text("Add something").face(.body).foregroundStyle(pal.dim).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading) }.buttonStyle(PressRow())
                    }
                    Part(title: "Studying") {
                        RulerField(label: "For each test", note: "Split over the three days before it.", value: app.studyHours, range: 1...12, big: 4, text: { "\($0) h" }) { app.setStudyHours($0) }
                        SwitchLine(label: "Study before practice", on: app.studyFirst) { app.setStudyFirst($0) }
                    }
                    Part(title: "This phone") {
                        SwitchLine(label: "Tell me 10 minutes before I leave", on: notify) { v in
                            notify = v; Trips.notificationsOn = v
                            if v { Task { await Trips.askPermission() } }
                            app.refreshTrips()
                        }
                        SwitchLine(label: "White look", on: app.light) { app.light = $0 }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Button("Sign out") { dismiss(); app.signOut() }.face(.body).foregroundStyle(pal.dim).frame(minHeight: 48)
                        Text("Tick \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""). Buses and trains: Ministry of Transport. Lessons and tests: your school’s site\(checked).")
                            .face(.small).foregroundStyle(pal.faint).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, Look.side).padding(.top, 40).padding(.bottom, 60)
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar(.hidden, for: .navigationBar)
            .background(.clear)
        }
        .sheet(item: $routine) { RoutineSheet(start: $0).sheetLook(pal, app) }
        .onAppear { name = app.name == "You" ? "" : app.name }
        .onDisappear(perform: saveName)
        .task { await app.school.loadClasses() }
    }

    private func saveName() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty && n != app.name { app.setName(n) }
    }
    private func className(_ s: School.Settings) -> String { s.cls.map { id in "\u{2068}" + (app.school.classes.first { $0.id == id }?.name ?? id) + "\u{2069}" } ?? "Pick yours" }
    private func groups(_ s: School.Settings) -> String {
        let g = app.school.groupSubjects.filter { picked(s, $0) }.map(Subjects.name)
        return g.isEmpty ? "Pick yours" : g.joined(separator: ", ")
    }
    private var checked: String {
        guard let at = app.school.fetchedAt else { return "" }
        let m = Int(Date().timeIntervalSince(at) / 60)
        return m < 1 ? ", checked just now" : m < 60 ? ", checked \(m) min ago" : ", checked \(m / 60) h ago"
    }
    private func lines(_ c: CommuteCfg) -> some View {
        HStack(spacing: 0) {
            Text("Lines I take").face(.body)
            Spacer()
            ForEach(["71", "72", "73", "74"], id: \.self) { l in
                let on = c.lines.contains(l)
                Button {
                    Buzz.tap()
                    var n = c
                    if on { if n.lines.count > 1 { n.lines.removeAll { $0 == l } } } else { n.lines.append(l) }
                    app.setCommute(n)
                } label: { Text(l).face(.body, on ? .semibold : .regular).foregroundStyle(on ? pal.ink : pal.ink.opacity(0.3)).frame(width: 44, height: 48).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Line \(l)").accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.trailing, -11)
    }
}

private func picked(_ s: School.Settings, _ g: String) -> Bool { s.mine.contains { School.norm($0.split(separator: "|").first.map(String.init) ?? $0) == g } }

// MARK: the three pickers (used in You and on the first open)

/// Every class of the school, one row per grade.
struct ClassGrid: View {
    var picked: (String) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    private var grades: [[(id: String, name: String)]] {
        var out: [(g: String, l: [(id: String, name: String)])] = []
        for c in app.school.classes {
            let g = String(c.id.prefix { $0 != "-" })
            if out.last?.g == g { out[out.count - 1].l.append(c) } else { out.append((g, [c])) }
        }
        return out.map(\.l)
    }
    var body: some View {
        let rows = grades, wide = max(4, rows.map(\.count).max() ?? 4)
        if rows.isEmpty { ProgressView().tint(pal.dim).frame(maxWidth: .infinity, minHeight: 200) }
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(rows, id: \.first!.id) { row in
                GridRow {
                    ForEach(row, id: \.id) { c in one(c) }
                    ForEach(row.count..<max(row.count, wide), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity).frame(height: 1).gridCellUnsizedAxes(.vertical) }
                }
            }
        }
    }
    private func one(_ c: (id: String, name: String)) -> some View {
        let on = c.id == app.schoolSettings.cls
        return Button {
            Buzz.tap()
            var s = app.schoolSettings
            if s.cls != c.id { s.cls = c.id; s.mine = []; app.setSchoolSettings(s) }
            picked(c.id)
        } label: {
            Text("\u{2068}\(c.name)\u{2069}").face(.lead, on ? .semibold : .regular).foregroundStyle(on || app.schoolSettings.cls == nil ? pal.ink : pal.dim)
                .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(PressRow())
    }
}

struct GroupTicks: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let s = app.schoolSettings
        ForEach(app.school.groupSubjects, id: \.self) { g in
            let on = picked(s, g)
            SwitchLine(label: Subjects.name(g), on: on) { v in
                var n = app.schoolSettings
                if v { n.mine.append(g) } else { n.mine.removeAll { School.norm($0.split(separator: "|").first.map(String.init) ?? $0) == g } }
                app.setSchoolSettings(n)
            }
        }
    }
}

struct StopSearch: View {
    var picked: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var q = ""
    var body: some View {
        let all = app.transit.homeStops(lines: [])
        let list = q.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.code.contains(q) }
        VStack(alignment: .leading, spacing: 0) {
            TextField("", text: $q, prompt: Text("Street or stop number").foregroundStyle(pal.faint)).face(.lead)
                .autocorrectionDisabled().submitLabel(.search).frame(minHeight: 56)
            if !app.transit.loaded { ProgressView().tint(pal.dim).padding(.vertical, 20) }
            else if list.isEmpty { Text("No stop like that. Try part of the street in Hebrew, or the number on the sign.").face(.body).foregroundStyle(pal.dim).fixedSize(horizontal: false, vertical: true) }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(list, id: \.code) { s in
                    Button {
                        Buzz.tap()
                        var c = app.commute
                        c.stop = s.code
                        let mine = s.lines.filter { ["71", "72", "73", "74"].contains($0) }
                        if !mine.isEmpty { c.lines = mine.sorted() }
                        app.setCommute(c)
                        picked()
                    } label: {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\u{2068}\(s.name)\u{2069}").face(.body).foregroundStyle(pal.ink)
                                Text("Bus \(s.lines.joined(separator: ", ")). Sign \(s.code).").face(.small).foregroundStyle(pal.faint)
                            }
                            Spacer(minLength: 0)
                            if app.commute.stop == s.code { TickMark(done: true, size: 18, weight: 2.5, faint: false) }
                        }
                        .frame(minHeight: 60)
                    }.buttonStyle(PressRow())
                }
            }
        }
    }
}

private struct PickerPage<C: View>: View {
    let title: String
    var note: String? = nil
    @ViewBuilder var content: C
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Button { dismiss() } label: { Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).foregroundStyle(pal.ink).frame(width: 44, height: 44) }
                    .glassEffect(.regular.interactive(), in: .circle).padding(.leading, -4).accessibilityLabel("Back")
                Text(title).face(.title).padding(.top, 22)
                if let note { Text(note).face(.body).foregroundStyle(pal.dim).padding(.top, 6).fixedSize(horizontal: false, vertical: true) }
                content.padding(.top, 18)
            }
            .padding(.horizontal, Look.side).padding(.top, 26).padding(.bottom, 60)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toolbar(.hidden, for: .navigationBar)
        .background(pal == .dark ? Color(white: 0.055) : pal.bg)
    }
}
struct ClassPage: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View { PickerPage(title: "Class") { ClassGrid { _ in dismiss() } } }
}
struct GroupsPage: View {
    var body: some View { PickerPage(title: "Groups", note: "Some lessons split. Tick yours, so your day starts and ends right.") { GroupTicks() } }
}
struct StopPage: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View { PickerPage(title: "Your stop", note: "Where you get on in the morning.") { StopSearch { dismiss() } } }
}

/// Something that repeats: its name, the days, from and to.
struct RoutineSheet: View {
    let start: Routine
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var r = Routine()
    @State private var ready = false
    @FocusState private var focus: Bool
    var body: some View {
        let new = !app.routine.contains { $0.id == start.id }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TextField("", text: $r.name, prompt: Text("Practice").foregroundStyle(pal.hair)).face(.title).focused($focus).submitLabel(.done)
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { d in
                        let on = r.days.contains(d)
                        Button { Buzz.tap(); if on { r.days.removeAll { $0 == d } } else { r.days.append(d); r.days.sort() } } label: {
                            VStack(spacing: 8) {
                                TickMark(done: on, size: 18, weight: 2.5, faint: false).opacity(on ? 1 : 0.4)
                                Text(IL.dayShort[d]).face(.small, on ? .semibold : .regular).foregroundStyle(on ? pal.ink : pal.faint)
                            }
                            .frame(maxWidth: .infinity, minHeight: 60).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(IL.dayLong[d]).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.top, 18).padding(.horizontal, -8)
                if ready {
                    RulerField(label: "From", value: r.start, range: 360...1425, step: 5, big: 60, text: IL.hhmm) { v in let len = r.end - r.start; r.start = v; r.end = min(1439, v + len) }
                    RulerField(label: "To", value: r.end, range: 375...1435, step: 5, big: 60, text: IL.hhmm) { v in r.end = max(r.start + 15, v) }
                }
                Button("Save") { var n = r; n.name = n.name.trimmingCharacters(in: .whitespaces); app.saveRoutine(n); Buzz.done(); dismiss() }
                    .buttonStyle(MainButton()).disabled(r.name.trimmingCharacters(in: .whitespaces).isEmpty || r.days.isEmpty).padding(.top, 20)
                if !new { Button("Remove it") { app.removeRoutine(start); dismiss() }.face(.body).foregroundStyle(pal.dim).frame(maxWidth: .infinity, minHeight: 52) }
            }
            .padding(.horizontal, Look.side).padding(.top, 40).padding(.bottom, 30)
        }
        .onAppear { guard !ready else { return }; r = start; ready = true; if start.name.isEmpty { focus = true } }
    }
}
