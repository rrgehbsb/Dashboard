import SwiftUI
import UniformTypeIdentifiers

/// Everything you set yourself. Class and groups are the same ones Tick uses.
struct TapeYouView: View {
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var room: Int64?
    @State private var path: [Page] = []
    @State private var picking = false
    @State private var money: (used: Double, limit: Double)?
    enum Page: String, Hashable { case cls, groups, itself, subjects, claude }

    var body: some View {
        let s = app.schoolSettings
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 40) {
                    Text(app.name).face(.number(64)).lineLimit(1).minimumScaleFactor(0.5).padding(.leading, -3)
                    Part(title: "Recording") {
                        NavigationLink(value: Page.itself) { ValueLine(label: "Start by itself", value: "How") }.buttonStyle(PressRow())
                        SwitchLine(label: "Ask me before school", note: "One button on the lock screen, ten minutes before the first lesson.", on: app.offers) { app.setOffers($0) }
                        NavigationLink(value: Page.subjects) { ValueLine(label: "What gets taped", value: taped) }.buttonStyle(PressRow())
                        Button { picking = true } label: { ValueLine(label: "Add a recording", value: app.adding.map { "\(Int($0 * 100))%" } ?? "") }.buttonStyle(PressRow())
                    }
                    Part(title: "School") {
                        NavigationLink(value: Page.cls) { ValueLine(label: "Class", value: app.classText) }.buttonStyle(PressRow())
                        if s.cls != nil, !app.school.groupSubjects.isEmpty { NavigationLink(value: Page.groups) { ValueLine(label: "Groups", value: app.groupsText) }.buttonStyle(PressRow()) }
                    }
                    Part(title: "Claude") {
                        SwitchLine(label: "Read every lesson for me", note: "Finds homework, tests and key points. Only the words are sent, never the sound.", on: app.reader == .api) { app.setReader($0 ? .api : .mine) }
                        if app.reader == .api, let m = money { ValueLine(label: "Money used", value: String(format: "$%.2f of $%.0f", m.used, m.limit)) }
                        NavigationLink(value: Page.claude) { ValueLine(label: "Let my own Claude read them", value: "How") }.buttonStyle(PressRow())
                        if let t = app.brainTrouble { Text(t).face(.small).foregroundStyle(pal.dim).fixedSize(horizontal: false, vertical: true) }
                    }
                    Part(title: "This phone") {
                        ValueLine(label: "Sound", value: room.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "")
                        SwitchLine(label: "White look", on: app.light) { app.light = $0 }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Button("Sign out") { dismiss(); app.signOut() }.face(.body).foregroundStyle(pal.dim).frame(minHeight: 48)
                        Text("Tape \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""). The words are written on this phone by zipformer2-66m-streaming-he (Yakov Kolani, CC BY 4.0) with sherpa-onnx. Maths by KaTeX.")
                            .face(.small).foregroundStyle(pal.faint).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, Look.side).padding(.top, 40).padding(.bottom, 60)
            }
            .toolbar(.hidden, for: .navigationBar)
            .background(.clear)
            .navigationDestination(for: Page.self) { p in
                switch p {
                case .cls: ClassPage(app: app)
                case .groups: GroupsPage(app: app, note: "Some lessons split. Tick yours, so each tape gets the right name.")
                case .itself: ItselfPage()
                case .subjects: TapedPage()
                case .claude: ClaudePage()
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio]) { r in
            guard case let .success(u) = r else { return }
            dismiss()
            Task { await app.add(u) }
        }
        .task {
            if app.demo, let p = UserDefaults.standard.string(forKey: "you").flatMap(Page.init) { path = [p] }
            room = app.demo ? 1_240_000_000 : await app.tapes.room()
            async let m = app.demo ? (0.42, 5) : Brain.spent(app.supa)
            await app.school.loadClasses()
            money = await m
        }
    }
    private var taped: String {
        let k = app.subjects.filter { app.skip.contains($0) }.map(Subjects.name)
        return k.isEmpty ? "Everything" : "All but \(ListFormatter.localizedString(byJoining: k))"
    }
}

private struct TapedPage: View {
    @Environment(TapeModel.self) private var app
    var body: some View {
        PickerPage(title: "What gets taped", note: "Only tape lessons where the teacher said yes.") {
            ForEach(app.subjects, id: \.self) { s in SwitchLine(label: Subjects.name(s), on: !app.skip.contains(s)) { app.setSkip(s, !$0) } }
        }
    }
}

/// iOS lets the owner of the phone decide what may start by itself: a one-time setup in Shortcuts.
private struct ItselfPage: View {
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.openURL) private var openURL
    var body: some View {
        PickerPage(title: "Start by itself", note: "You set this up once, in Apple’s Shortcuts app. After that every school day tapes itself, without touching the phone.") {
            VStack(alignment: .leading, spacing: 18) {
                step("Open Shortcuts and tap Automation at the bottom, then +.")
                step("Pick Time of Day. Set it to \(IL.hhmm(first - 5)), Weekly, Sunday to Thursday.")
                step("Choose Run Immediately, then Next.")
                step("Search for Tape and pick Record school.")
                Text("Tape knows your timetable: on a day off it doesn’t start, and it leaves out the breaks.").face(.body).foregroundStyle(pal.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                Button("Open Shortcuts") { openURL(URL(string: "shortcuts://")!) }.buttonStyle(MainButton()).padding(.top, 6)
            }
        }
    }
    private var first: Int { (0..<7).compactMap { app.slots(IL.add(IL.today, $0)).first?.start }.min() ?? 465 }
    private func step(_ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Capsule().fill(pal.ink).frame(width: 14, height: 2.5).offset(y: -5)
            Text(s).face(.body).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// "Fetch all the info you need from here": a private link that lets your own Claude read your
/// lessons, write notes and practice tests, without using the key on the server.
private struct ClaudePage: View {
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var copied = false
    var body: some View {
        PickerPage(title: "Your own Claude", note: "Connect it once. Then just say: “Get everything from Tape for my physics test and quiz me.”") {
            VStack(alignment: .leading, spacing: 18) {
                step("Copy your private link.")
                Button(copied ? "Copied" : "Copy the link") {
                    UIPasteboard.general.string = app.claudeLink
                    Buzz.done(); withAnimation(Look.quick) { copied = true }
                }
                .buttonStyle(MainButton())
                step("In Claude on the web, open Settings, Connectors, Add custom connector. Paste it, call it Tape and choose No sign-in.")
                step("Ask it anything about your lessons.")
                step("Want them written up every day? Make a scheduled task in Claude that says: “Write up my new lessons in Tape.”")
                Text("Whoever has the link can read your lessons, so don’t send it to anyone. A new link switches the old one off.").face(.body).foregroundStyle(pal.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                Button("Make a new link") { app.newClaudeLink(); withAnimation(Look.quick) { copied = false } }.face(.body).foregroundStyle(pal.dim).frame(minHeight: 48)
            }
        }
    }
    private func step(_ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Capsule().fill(pal.ink).frame(width: 14, height: 2.5).offset(y: -5)
            Text(s).face(.body).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension TapeModel {
    var claudeLink: String {
        if row("settings")?.get("claudeKey")?.string == nil { newClaudeLink() }
        return Supa.site.appendingPathComponent("api/tape").absoluteString + "?k=" + (row("settings")?.get("claudeKey")?.string ?? "")
    }
    func newClaudeLink() {
        var b = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, b.count, &b)
        row("settings")?.set("claudeKey", .str(b.map { String(format: "%02x", $0) }.joined()))
    }
}
