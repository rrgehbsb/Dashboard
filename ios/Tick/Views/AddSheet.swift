import SwiftUI

/// The round + : one box for everything (a to-do, a test, homework, what you ate). It says
/// what it understood and where it'll go before you add it.
struct AddSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var pick: String? = nil      // a day you tapped (wins over the text)
    @State private var calOpen = false
    @State private var month = 0                // months after this one, for the calendar
    @State private var recent: [(what: String, place: String)] = []
    @State private var tickID: UUID? = nil
    @State private var note = ""
    @State private var busy = false
    @FocusState private var focused: Bool

    static let tries = ["bio homework friday", "english essay in 2 weeks", "matriculation exam 19 oct 2027", "ate chicken and rice"]

    var body: some View {
        let parsed = SmartAdd.parse(text, defaultDk: IL.today)
        let dk = parsed?.kind == .food ? IL.today : (pick ?? parsed?.dk ?? IL.today)
        let has = parsed != nil
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    Text("Add anything").font(.syne(32)).tracking(-1.3).foregroundStyle(pal.ink)
                        .lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 19, weight: .semibold)).foregroundStyle(pal.ink).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, -10)
                    .accessibilityLabel("Close")
                }
                Text(app.schoolSettings.cls != nil ? "Tests from your class calendar show up by themselves." : "Homework, a test, a to-do or what you ate.")
                    .font(.geist(14)).foregroundStyle(pal.faint).padding(.top, 4)
                    .fixedSize(horizontal: false, vertical: true)

                TextField("", text: $text, prompt: Text("math test 17 dec").foregroundStyle(pal.faint))
                    .font(.geist(24, .medium)).foregroundStyle(pal.ink)
                    .focused($focused)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { add(parsed, dk: dk) }
                    .onChange(of: text) { _, _ in pick = nil; note = "" }
                    .padding(.vertical, 8)
                    .overlay(alignment: .bottom) { Rectangle().fill(has ? Palette.accent : pal.line).frame(height: 2) }
                    .padding(.top, 18)
                    .accessibilityLabel("Type what you want to add")

                if parsed?.kind != .food { whens(dk).padding(.top, 12) }
                if calOpen { calendar(dk).padding(.top, 10).transition(.opacity) }

                VStack(alignment: .leading, spacing: 0) {
                    if let p = parsed {
                        HStack(alignment: .top, spacing: 12) {
                            Circle().fill(Palette.accent).frame(width: 8, height: 8).padding(.top, 8)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(what(p, dk)).font(.geist(18, .semibold)).foregroundStyle(pal.ink).fixedSize(horizontal: false, vertical: true)
                                Text(whereText(p, dk)).font(.geist(15)).foregroundStyle(pal.sub).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    } else {
                        Text("Homework, a test, gym, a to-do or what you ate. Say it the way you’d text a friend.")
                            .font(.geist(15)).foregroundStyle(pal.sub).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(minHeight: 64, alignment: .top)
                .padding(.top, 14)

                HStack(spacing: 14) {
                    Button { add(parsed, dk: dk) } label: {
                        Text("Add →").font(.syne(26)).foregroundStyle(has ? pal.ink : pal.faint)
                            .padding(.bottom, 7)
                            .overlay(alignment: .bottom) { Rectangle().fill(has ? Palette.accent : .clear).frame(height: 4) }
                            .frame(minHeight: 50).contentShape(Rectangle())
                    }
                    .buttonStyle(PushStyle())
                    .disabled(!has || busy)
                    if busy { ProgressView().tint(pal.sub) }
                }
                .padding(.top, 4)
                .overlay(alignment: .topLeading) {
                    if let id = tickID {
                        BigTick().id(id).scaleEffect(0.75).offset(x: 20, y: -90)
                    }
                }
                if !note.isEmpty {
                    Text(note).font(.geist(14)).foregroundStyle(pal.sub).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
                }

                if !recent.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Added").font(.geist(14)).foregroundStyle(pal.faint)
                        ForEach(Array(recent.enumerated()), id: \.offset) { _, r in
                            (Text("✓  ").font(.geist(16, .bold)).foregroundStyle(Palette.accent)
                             + Text(r.what).font(.geist(16, .semibold)).foregroundStyle(pal.ink)
                             + Text(" · " + r.place).font(.geist(16)).foregroundStyle(pal.sub))
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.vertical, 6)
                        }
                        Button {
                            dismiss()
                            NotificationCenter.default.post(name: .tickShowWeek, object: nil)
                        } label: {
                            Text("See it on your Week").font(.geist(15, .semibold)).foregroundStyle(pal.ink).underline()
                                .frame(minHeight: 40)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 12)
                    .overlay(alignment: .top) { Hairline() }
                    .padding(.top, 16)
                }

                if !calOpen {
                    Text("Try").font(.geist(14)).foregroundStyle(pal.faint).padding(.top, 24)
                    ForEach(Self.tries, id: \.self) { x in
                        Button { text = x; pick = nil; calOpen = false; focused = true } label: {
                            HStack {
                                Text(x).font(.geist(17)).foregroundStyle(pal.ink)
                                Spacer()
                                Image(systemName: "arrow.up.right").font(.system(size: 14, weight: .bold)).foregroundStyle(pal.faint)
                            }
                            .frame(minHeight: 50).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .bottom) { Hairline() }
                    }
                }
            }
            .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 40)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.large])
        .overlay(alignment: .bottom) { UndoBar().padding(.bottom, 8) }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: app.undo?.id)
        .onAppear {
            focused = true
            if app.demo, let t = UserDefaults.standard.string(forKey: "addText") { text = t }
        }
    }

    // MARK: day choice

    private func whens(_ dk: String) -> some View {
        let n = IL.daysFrom(dk)
        let items: [(String, Bool, () -> Void)] = [
            ("Today", n == 0 && !calOpen, { pick = IL.today; calOpen = false }),
            ("Tomorrow", n == 1 && !calOpen, { pick = IL.add(IL.today, 1); calOpen = false }),
            (n > 1 ? Self.nice(dk) : "Pick a date", n > 1 || calOpen, {
                month = max(0, (IL.year(dk) - IL.year(IL.today)) * 12 + IL.month(dk) - IL.month(IL.today))
                withAnimation(.easeOut(duration: 0.2)) { calOpen.toggle() }
            })
        ]
        return HStack(spacing: 18) {
            ForEach(items.indices, id: \.self) { i in
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    items[i].2()
                } label: {
                    Text(items[i].0).font(.geist(16, .semibold)).foregroundStyle(items[i].1 ? pal.ink : pal.faint)
                        .padding(.bottom, 5)
                        .overlay(alignment: .bottom) { Rectangle().fill(items[i].1 ? Palette.accent : .clear).frame(height: 3) }
                        .frame(minHeight: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(items[i].1 ? .isSelected : [])
            }
        }
    }

    private func calendar(_ sel: String) -> some View {
        let t = IL.today
        var c = DateComponents(); c.year = IL.year(t); c.month = IL.month(t) + month; c.day = 1; c.hour = 12
        let first = IL.cal.date(from: c) ?? IL.now
        let firstDk = IL.dk(first)
        let lead = IL.weekday(firstDk)
        let inMonth = IL.month(firstDk)
        let label = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"][inMonth - 1] + " \(IL.year(firstDk))"
        let cells = (0..<42).map { IL.add(firstDk, $0 - lead) }
        return VStack(spacing: 4) {
            HStack {
                Button { month = max(0, month - 1) } label: { Image(systemName: "chevron.left").font(.system(size: 16, weight: .bold)).frame(width: 44, height: 44) }
                    .buttonStyle(.plain).foregroundStyle(month > 0 ? pal.ink : pal.faint).padding(.leading, -10)
                    .accessibilityLabel("Previous month")
                Spacer()
                Text(label).font(.geist(16, .semibold)).foregroundStyle(pal.ink)
                Spacer()
                Button { month += 1 } label: { Image(systemName: "chevron.right").font(.system(size: 16, weight: .bold)).frame(width: 44, height: 44) }
                    .buttonStyle(.plain).foregroundStyle(pal.ink).padding(.trailing, -10)
                    .accessibilityLabel("Next month")
            }
            HStack(spacing: 2) {
                ForEach(Array(["S", "M", "T", "W", "T", "F", "S"].enumerated()), id: \.offset) { _, d in
                    Text(d).font(.geist(12)).foregroundStyle(pal.faint).frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                ForEach(cells, id: \.self) { d in
                    let mine = IL.month(d) == inMonth, past = d < t, on = d == sel
                    Button {
                        guard mine, !past else { return }
                        UISelectionFeedbackGenerator().selectionChanged()
                        pick = d
                        withAnimation(.easeOut(duration: 0.2)) { calOpen = false }
                    } label: {
                        Text("\(IL.dayNum(d))").font(.mono(14))
                            .foregroundStyle(on ? Color(hex: 0x111111) : past ? pal.faint : pal.ink)
                            .frame(maxWidth: .infinity).frame(height: 38)
                            .background(on ? Palette.accent : past ? .clear : pal.track, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .opacity(mine ? 1 : 0)
                    .disabled(!mine || past)
                    .accessibilityLabel(Self.nice(d))
                }
            }
        }
    }

    // MARK: words

    /// "today", "tomorrow", "Thursday 17 Dec" (with the year if it's another year)
    static func nice(_ dk: String) -> String {
        let n = IL.daysFrom(dk)
        if n == 0 { return "today" }
        if n == 1 { return "tomorrow" }
        return "\(IL.dayLong[IL.weekday(dk)]) \(IL.dayNum(dk)) \(IL.monthShort[IL.month(dk) - 1])" + (IL.year(dk) != IL.year(IL.today) ? " \(IL.year(dk))" : "")
    }
    /// " (in 3 days)", " (in about 1 month)"
    static func away(_ dk: String) -> String {
        let n = IL.daysFrom(dk)
        if n <= 1 { return "" }
        if n < 7 { return " (in \(n) days)" }
        if n < 28 { let w = Int((Double(n) / 7).rounded()); return " (in \(w) week\(w > 1 ? "s" : ""))" }
        if n < 330 { let m = max(1, Int((Double(n) / 30.4).rounded())); return " (in about \(m) month\(m > 1 ? "s" : ""))" }
        let y = max(1, Int((Double(n) / 365).rounded())); return " (in about \(y) year\(y > 1 ? "s" : ""))"
    }

    private func what(_ p: Parsed, _ dk: String) -> String {
        let at = p.at.map { " at " + IL.hhmm($0) } ?? ""
        switch p.kind {
        case .food: return "Food: \(p.title)"
        case .homework: return "\(p.title) · due \(Self.nice(dk))\(at)\(Self.away(dk))"
        default: return "\(p.title) · \(Self.nice(dk))\(at)\(Self.away(dk))"
        }
    }

    private func whereText(_ p: Parsed, _ dk: String) -> String {
        let n = IL.daysFrom(dk)
        let place = n <= 6 ? "on your Week" : "in Coming up on your Week"
        switch p.kind {
        case .test: return "Goes \(place). The app plans study time before it."
        case .homework: return "Shows under “Tests and homework” on Today and \(place)."
        case .food: return "Logged under Gym & food, with calories and protein."
        case .todo: return n == 0 ? "Shows in your list on Today." : "Goes \(place)" + (p.at.map { ", at \(IL.hhmm($0))" } ?? "") + "."
        }
    }

    private func add(_ parsed: Parsed?, dk: String) {
        guard var p = parsed, !busy else { return }
        if p.kind != .food { p.dk = dk }
        let n = IL.daysFrom(dk)
        let w = what(p, dk).replacingOccurrences(of: " · ", with: ", ").replacingOccurrences(of: Self.away(dk), with: "")
        let place = p.kind == .food ? "today’s food" : n == 0 ? "Today" : n <= 6 ? "Week" : "Coming up"
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        tickID = UUID()
        if p.kind == .food {
            busy = true
            Task {
                note = await app.logFood(p.title)
                busy = false
                recent.insert((w, place), at: 0)
                recent = Array(recent.prefix(3))
            }
        } else {
            app.add(p)
            recent.insert((w, place), at: 0)
            recent = Array(recent.prefix(3))
        }
        text = ""
        pick = nil
        calOpen = false
    }
}
