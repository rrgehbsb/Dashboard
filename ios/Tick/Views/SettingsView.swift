import SwiftUI

/// You and settings (behind the round letter at the top of Today).
struct SettingsView: View {
    var startWithSetup = false
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var notify = Trips.notificationsOn

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    Text(startWithSetup ? "Set up" : "You").font(.syne(34)).foregroundStyle(pal.ink).padding(.top, 10)
                    if !startWithSetup {
                        group("Your name") {
                            TextField("", text: $name, prompt: Text("Your first name").foregroundStyle(pal.faint))
                                .font(.geist(18)).foregroundStyle(pal.ink).frame(minHeight: 48)
                                .onSubmit { app.setName(name) }
                                .overlay(alignment: .bottom) { Hairline() }
                        }
                    }
                    schoolGroup
                    busGroup
                    if !startWithSetup {
                        group("Look and reminders") {
                            toggle("Light look", isOn: Binding(get: { app.light }, set: { app.light = $0 }))
                            toggle("Remind me 10 minutes before I need to leave", isOn: Binding(get: { notify }, set: { v in
                                notify = v; Trips.notificationsOn = v
                                if v { Task { await Trips.askPermission() } }
                                app.refreshTrips()
                            }))
                        }
                        group("Account") {
                            Text(app.supa.session?.email ?? (app.demo ? "Demo" : "")).font(.geist(16)).foregroundStyle(pal.sub)
                            SmallLink(title: "Sign out") { dismiss(); app.signOut() }
                        }
                        Text("Tick 0.1. Timetables come from the Ministry of Transport and your school’s website.")
                            .font(.geist(13)).foregroundStyle(pal.faint).fixedSize(horizontal: false, vertical: true)
                    } else {
                        BigLinkButton(title: "Done") { dismiss() }
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 40)
            }
            .background(pal.sheet)
            .toolbar(.hidden, for: .navigationBar)
        }
        .onAppear { name = app.name == "You" ? "" : app.name }
        .onDisappear {
            let n = name.trimmingCharacters(in: .whitespaces)
            if !n.isEmpty && n != app.name { app.setName(n) }
            if startWithSetup || app.commute.setup { Task { await Trips.askPermission() } }
        }
        .task { await app.school.loadClasses() }
    }

    // MARK: school

    private var schoolGroup: some View {
        let s = app.schoolSettings
        return group("School") {
            Menu {
                ForEach(app.school.classes, id: \.id) { c in
                    Button(c.name) { var n = s; n.cls = c.id; n.mine = []; app.setSchoolSettings(n) }
                }
            } label: {
                row("Your class", value: s.cls.map { c in app.school.classes.first { $0.id == c }?.name ?? c } ?? "Pick")
            }
            let groups = app.school.groupSubjects
            if s.cls != nil && !groups.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your groups").font(.geist(16, .medium)).foregroundStyle(pal.ink).padding(.top, 10)
                    Text("Some lessons split into groups. Tick yours, so your day starts and ends at the right time.")
                        .font(.geist(14)).foregroundStyle(pal.faint).fixedSize(horizontal: false, vertical: true)
                    ForEach(groups, id: \.self) { g in
                        let on = s.mine.contains { School.norm($0.split(separator: "|").first.map(String.init) ?? $0) == g }
                        Button {
                            var n = s
                            if on { n.mine.removeAll { School.norm($0.split(separator: "|").first.map(String.init) ?? $0) == g } } else { n.mine.append(g) }
                            app.setSchoolSettings(n)
                        } label: {
                            HStack(spacing: 12) {
                                Checkbox(done: on)
                                Text(Subjects.name(g) == g ? g : "\(Subjects.name(g)) · \(g)").font(.geist(16)).foregroundStyle(pal.ink)
                                Spacer()
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            stepper("I can arrive up to", value: s.lateMin, unit: "min late", range: 0...30, step: 5) { v in var n = s; n.lateMin = v; app.setSchoolSettings(n) }
            if s.lateMin > 0 {
                toggle("Only on days that start at 07:45", isOn: Binding(get: { !s.lateAll }, set: { v in var n = s; n.lateAll = !v; app.setSchoolSettings(n) }))
            }
        }
    }

    // MARK: bus

    private var busGroup: some View {
        let c = app.commute
        return group("Your bus") {
            NavigationLink {
                StopPicker().environment(app).environment(\.pal, pal)
            } label: {
                row("Bus stop", value: c.stop.map { app.transit.stopName($0) } ?? "Pick")
            }
            .buttonStyle(.plain)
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
                        Text(l).font(.mono(16, .semibold)).foregroundStyle(on ? Color(hex: 0x111111) : pal.sub)
                            .frame(width: 44, height: 40)
                            .background(on ? Palette.accent : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? .clear : pal.line, lineWidth: 1))
                    }
                    .buttonStyle(PressScale())
                }
            }
            .frame(minHeight: 48)
            .overlay(alignment: .bottom) { Hairline() }
            stepper("Walk to the stop", value: c.walk1, unit: "min", range: 1...20, step: 1) { v in var n = c; n.walk1 = v; app.setCommute(n) }
            stepper("Time on the platform", value: c.buffer, unit: "min", range: 2...15, step: 1) { v in var n = c; n.buffer = v; app.setCommute(n) }
        }
    }

    // MARK: bits

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.geist(14, .semibold)).foregroundStyle(pal.faint).padding(.bottom, 4)
            content()
        }
    }
    private func row(_ label: String, value: String) -> some View {
        HStack {
            Text(label).font(.geist(16)).foregroundStyle(pal.ink)
            Spacer()
            Text(value).font(.geist(16, .medium)).foregroundStyle(value == "Pick" ? Palette.accent : pal.sub).multilineTextAlignment(.trailing)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(pal.faint)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { Hairline() }
    }
    private func toggle(_ label: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(label).font(.geist(16)).foregroundStyle(pal.ink).fixedSize(horizontal: false, vertical: true) }
            .tint(Palette.accent)
            .frame(minHeight: 48)
            .overlay(alignment: .bottom) { Hairline() }
    }
    private func stepper(_ label: String, value: Int, unit: String, range: ClosedRange<Int>, step: Int, set: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.geist(16)).foregroundStyle(pal.ink).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button { set(max(range.lowerBound, value - step)) } label: { Image(systemName: "minus").frame(width: 40, height: 40) }
                .buttonStyle(PressScale()).foregroundStyle(pal.ink).disabled(value <= range.lowerBound)
            Text("\(value) \(unit)").font(.mono(15)).foregroundStyle(pal.ink).frame(minWidth: 70)
            Button { set(min(range.upperBound, value + step)) } label: { Image(systemName: "plus").frame(width: 40, height: 40) }
                .buttonStyle(PressScale()).foregroundStyle(pal.ink).disabled(value >= range.upperBound)
        }
        .frame(minHeight: 48)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// Search the stops your bus (71–74) stops at.
struct StopPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    var body: some View {
        let c = app.commute
        let all = app.transit.homeStops(lines: [])
        let list = q.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.code.contains(q) }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Your bus stop").font(.syne(30)).foregroundStyle(pal.ink).padding(.top, 10)
                Text("Where you get on in the morning. Type a street name (in Hebrew) or the stop number from the sign.")
                    .font(.geist(15)).foregroundStyle(pal.sub).fixedSize(horizontal: false, vertical: true).padding(.vertical, 8)
                TextField("", text: $q, prompt: Text("Search").foregroundStyle(pal.faint))
                    .font(.geist(18)).foregroundStyle(pal.ink).frame(minHeight: 48)
                    .autocorrectionDisabled()
                    .overlay(alignment: .bottom) { Rectangle().fill(Palette.accent).frame(height: 2) }
                if !app.transit.loaded { ProgressView().padding(.top, 20) }
                ForEach(list.prefix(80), id: \.code) { s in
                    Button {
                        var n = c; n.stop = s.code; app.setCommute(n)
                        UISelectionFeedbackGenerator().selectionChanged()
                        dismiss()
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.name).font(.geist(17, .medium)).foregroundStyle(pal.ink)
                                Text("Stop \(s.code) · lines \(s.lines.joined(separator: ", "))").font(.geist(14)).foregroundStyle(pal.faint)
                            }
                            Spacer()
                            if c.stop == s.code { Image(systemName: "checkmark").foregroundStyle(Palette.accent) }
                        }
                        .padding(.vertical, 10).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .bottom) { Hairline() }
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 30)
        }
        .background(pal.sheet)
    }
}
