import SwiftUI

/// First open: four quick questions, so Today can plan your day straight away
/// (class, your groups, your bus stop, whether you may come in late).
/// The same steps as the website's first open (tick/app.js renderSetup).
struct SetupFlow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    enum Step { case cls, wait, groups, stop, late }
    @State private var step: Step = .cls
    @State private var q = ""

    var body: some View {
        ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Step \(number) of 4").font(.geist(15)).foregroundStyle(pal.sub).padding(.top, 24)
                    switch step {
                    case .cls, .wait: classStep
                    case .groups: groupsStep
                    case .stop: stopStep
                    case .late: lateStep
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 40)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(pal.bg.ignoresSafeArea())
        .task {
            if app.schoolSettings.cls != nil { step = app.commute.stop == nil ? .stop : .late }
            // for testing: -demoNew YES -setupStep groups|stop|late
            if app.demo, let t = UserDefaults.standard.string(forKey: "setupStep") {
                if t != "groups" { var n = app.schoolSettings; n.cls = "11-3"; app.setSchoolSettings(n) }
                step = t == "groups" ? .groups : t == "stop" ? .stop : .late
                if t == "groups" { var n = app.schoolSettings; n.cls = "11-3"; app.setSchoolSettings(n) }
            }
            await app.school.loadClasses()
        }
    }

    private var number: Int {
        switch step {
        case .cls, .wait: return 1
        case .groups: return 2
        case .stop: return 3
        case .late: return 4
        }
    }

    private func title(_ big: String, _ small: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            BigSentence(text: big, size: 42, color: UIColor(pal.ink)).padding(.top, 14)
            Text(small).font(.geist(16)).foregroundStyle(pal.sub).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12).padding(.bottom, 18)
        }
    }

    // MARK: 1 · class

    private var classStep: some View {
        let cur = app.schoolSettings.cls
        return VStack(alignment: .leading, spacing: 0) {
            title("Which class are you in?", "Your lessons and tests come straight from the school’s website.")
            if step == .wait {
                HStack(spacing: 10) { ProgressView(); Text("Getting your timetable").font(.geist(16)).foregroundStyle(pal.sub) }
                    .padding(.vertical, 12)
            } else if app.school.classes.isEmpty {
                HStack(spacing: 10) { ProgressView(); Text("Loading the classes").font(.geist(16)).foregroundStyle(pal.sub) }
                    .padding(.vertical, 12)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 0) {
                    ForEach(app.school.classes, id: \.id) { c in
                        let on = c.id == cur
                        Button { pick(c.id) } label: {
                            Text(c.name).font(.geist(18, .semibold))
                                .foregroundStyle(on ? Color(hex: 0x111111) : pal.ink)
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .background(on ? Palette.accent : Color.clear)
                                .overlay(Rectangle().stroke(pal.line, lineWidth: 1))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            SmallLink(title: "Not at this school? Skip") { app.skipSetup(); app.setupOpen = false }
                .padding(.top, 14)
        }
    }

    private func pick(_ id: String) {
        var s = app.schoolSettings
        s.cls = id; s.mine = []
        app.setSchoolSettings(s)
        UISelectionFeedbackGenerator().selectionChanged()
        step = .wait
        Task {
            // wait for the class's timetable (it says which lessons split into groups)
            for _ in 0..<60 {
                if app.school.cls == id && (app.school.fetchedAt != nil || app.school.failed) { break }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            step = app.school.groupSubjects.isEmpty ? .stop : .groups
        }
    }

    // MARK: 2 · groups

    private var groupsStep: some View {
        let s = app.schoolSettings
        return VStack(alignment: .leading, spacing: 0) {
            title("Which groups are you in?", "Some lessons split into groups. Tick yours, so your day starts and ends at the right time.")
            Hairline()
            ForEach(app.school.groupSubjects, id: \.self) { g in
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
                    .frame(minHeight: 50).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) { Hairline() }
            }
            BigLinkButton(title: "Next") { step = .stop }.padding(.top, 18)
        }
    }

    // MARK: 3 · bus stop

    private var stopStep: some View {
        let all = app.transit.homeStops(lines: [])
        let list = q.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.code.contains(q) }
        return VStack(alignment: .leading, spacing: 0) {
            title("Where do you get the bus?", "The stop where you get on in the morning. Type the street (in Hebrew) or the number on the stop sign.")
            TextField("", text: $q, prompt: Text("Search for your stop").foregroundStyle(pal.faint))
                .font(.geist(18)).foregroundStyle(pal.ink).frame(minHeight: 48)
                .autocorrectionDisabled()
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.accent).frame(height: 2) }
            if !app.transit.loaded {
                HStack(spacing: 10) { ProgressView(); Text("Loading the bus timetable").font(.geist(16)).foregroundStyle(pal.sub) }
                    .padding(.vertical, 14)
            } else if list.isEmpty {
                Text("No stop found. Try part of the street name, or the number on the sign.")
                    .font(.geist(15)).foregroundStyle(pal.sub).fixedSize(horizontal: false, vertical: true).padding(.vertical, 14)
            }
            ForEach(list.prefix(60), id: \.code) { s in
                Button { choose(s.code, s.lines) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.name).font(.geist(17, .medium)).foregroundStyle(pal.ink)
                        Text("Stop \(s.code) · lines \(s.lines.joined(separator: ", "))").font(.geist(14)).foregroundStyle(pal.faint)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 10).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) { Hairline() }
            }
            if list.count > 60 {
                Text("\(list.count - 60) more stops. Type to find yours.").font(.geist(14)).foregroundStyle(pal.faint).padding(.top, 10)
            }
            SmallLink(title: "I don’t take the bus") { app.skipSetup(); step = .late }.padding(.top, 14)
        }
    }

    private func choose(_ code: String, _ lines: [String]) {
        var c = app.commute
        c.stop = code
        let mine = lines.filter { ["71", "72", "73", "74"].contains($0) }
        if !mine.isEmpty { c.lines = mine.sorted() }
        app.setCommute(c)
        UISelectionFeedbackGenerator().selectionChanged()
        step = .late
    }

    // MARK: 4 · late

    private var lateStep: some View {
        let s = app.schoolSettings
        return VStack(alignment: .leading, spacing: 0) {
            title("Can you come in a bit late?", "Some classes come from another city and are allowed to arrive after the first lesson starts. Leave it at 0 if you can’t.")
            Hairline()
            HStack(spacing: 10) {
                Text("I can arrive up to").font(.geist(16)).foregroundStyle(pal.ink)
                Spacer()
                Button { var n = s; n.lateMin = max(0, s.lateMin - 5); app.setSchoolSettings(n) } label: { Image(systemName: "minus").frame(width: 40, height: 40) }
                    .buttonStyle(PressScale()).foregroundStyle(Palette.accent).disabled(s.lateMin <= 0)
                Text("\(s.lateMin) min late").font(.mono(15)).foregroundStyle(pal.ink).frame(minWidth: 92)
                Button { var n = s; n.lateMin = min(30, s.lateMin + 5); app.setSchoolSettings(n) } label: { Image(systemName: "plus").frame(width: 40, height: 40) }
                    .buttonStyle(PressScale()).foregroundStyle(Palette.accent).disabled(s.lateMin >= 30)
            }
            .frame(minHeight: 52)
            .overlay(alignment: .bottom) { Hairline() }
            if s.lateMin > 0 {
                Toggle(isOn: Binding(get: { !s.lateAll }, set: { v in var n = s; n.lateAll = !v; app.setSchoolSettings(n) })) {
                    Text("Only on days that start at 07:45").font(.geist(16)).foregroundStyle(pal.ink)
                }
                .tint(Palette.accent)
                .frame(minHeight: 52)
                .overlay(alignment: .bottom) { Hairline() }
            }
            BigLinkButton(title: "Show my day") { finish() }.padding(.top, 18)
        }
    }

    private func finish() {
        if !app.isSetUp { app.skipSetup() }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.easeOut(duration: 0.25)) { app.setupOpen = false }
        app.refreshTrips()
        Task { await Trips.askPermission() }
    }
}
