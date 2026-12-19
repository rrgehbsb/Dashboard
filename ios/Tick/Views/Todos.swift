import SwiftUI

/// Today's to-dos: tap the box to tick (it stays, crossed out, so you can untick it);
/// press and hold for move/delete. Unfinished ones move to tomorrow by themselves.
struct TodoSection: View {
    @Binding var sheet: TodayView.Sheet?
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    static let shown = 5

    var body: some View {
        let list = app.todos(IL.today)
        let open = list.filter { !$0.done }.count
        let tomorrow = app.todos(IL.add(IL.today, 1)).filter { !$0.done }.count
        VStack(alignment: .leading, spacing: 0) {
            SectionHead(title: "To do", trailing: list.isEmpty ? "" : open == 0 ? "all done" : "\(open) left")
            ForEach(list.prefix(Self.shown)) { t in TodoRow(t: t) }
            if list.count > Self.shown || tomorrow > 0 {
                Button { sheet = .todos } label: {
                    HStack {
                        Text(moreText(list.count - Self.shown, tomorrow)).font(.geist(15)).foregroundStyle(pal.sub)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) { Hairline() }
            }
            AddBar()
        }
    }

    private func moreText(_ more: Int, _ tomorrow: Int) -> String {
        var parts: [String] = []
        if more > 0 { parts.append("\(more) more today") }
        if tomorrow > 0 { parts.append("\(tomorrow) for tomorrow") }
        return parts.joined(separator: " · ")
    }
}

struct TodoRow: View {
    let t: AppModel.Todo
    var showWhen = true
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var bump = 0

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                bump += 1
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { app.toggle(t) }
            } label: {
                Checkbox(done: t.done).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(PressScale())
            .padding(.horizontal, -12)
            .sensoryFeedback(.impact(weight: .medium), trigger: bump)
            .accessibilityLabel(t.done ? "Not done: \(t.text)" : "Done: \(t.text)")

            StrikeText(text: t.text, done: t.done)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            if showWhen, let w = whenText {
                Text(w).font(.geist(13)).foregroundStyle(pal.faint)
            }
        }
        .frame(minHeight: 46)
        .overlay(alignment: .bottom) { Hairline() }
        .contentShape(Rectangle())
        .contextMenu {
            if t.dk == IL.today {
                Button("Move to tomorrow", systemImage: "arrow.right") { app.move(t, to: IL.add(IL.today, 1)) }
            } else {
                Button("Move to today", systemImage: "arrow.left") { app.move(t, to: IL.today) }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { app.remove(t) }
        }
    }

    private var whenText: String? {
        if let at = t.at { return IL.hhmm(at) }
        if let c = t.carried {
            let d = IL.daysFrom(c)
            if d == -1 { return "from yesterday" }
            if d < -1 && d > -7 { return "from \(IL.dayShort[IL.weekday(c)])" }
            if d <= -7 { return "from \(IL.dayNum(c)) \(IL.monthShort[IL.month(c) - 1])" }
        }
        return nil
    }
}

/// One box for everything: to-dos, tests, homework. Shows what it understood first.
struct AddBar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var text = ""
    @State private var forTomorrow = false
    @State private var added = 0
    @FocusState private var focused: Bool

    var body: some View {
        let parsed = SmartAdd.parse(text, defaultDk: IL.add(IL.today, forTomorrow ? 1 : 0))
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "plus").font(.system(size: 17, weight: .bold)).foregroundStyle(focused ? Palette.accent : pal.faint)
                    .frame(width: 21)
                TextField("", text: $text, prompt: Text("Add a to-do, test or homework").foregroundStyle(pal.faint))
                    .font(.geist(17))
                    .foregroundStyle(pal.ink)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { add(parsed) }
                    .frame(minHeight: 48)
            }
            if focused || parsed != nil {
                HStack(spacing: 4) {
                    if parsed?.dateGiven != true {
                        whenButton("Today", on: !forTomorrow) { forTomorrow = false }
                        whenButton("Tomorrow", on: forTomorrow) { forTomorrow = true }
                    }
                    if let p = parsed {
                        Text(p.preview).font(.geist(14, .medium)).foregroundStyle(pal.sub)
                            .padding(.leading, parsed?.dateGiven == true ? 6 : 10)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button { add(p) } label: {
                            Text("Add").font(.geist(15, .semibold)).foregroundStyle(Palette.accent).frame(minWidth: 44, minHeight: 40)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Spacer()
                        Text("Try “math test thu”").font(.geist(14)).foregroundStyle(pal.faint)
                    }
                }
                .padding(.leading, 27)
                .transition(.opacity)
            }
        }
        .sensoryFeedback(.success, trigger: added)
        .animation(.easeOut(duration: 0.15), value: parsed == nil)
        .animation(.easeOut(duration: 0.15), value: focused)
    }

    private func whenButton(_ title: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(title).font(.geist(14, .semibold))
                .foregroundStyle(on ? pal.ink : pal.faint)
                .padding(.bottom, 3)
                .overlay(alignment: .bottom) { if on { Rectangle().fill(Palette.accent).frame(height: 2) } }
                .padding(.horizontal, 6)
                .frame(minHeight: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func add(_ p: Parsed?) {
        guard let p else { return }
        app.add(p)
        added += 1
        text = ""
    }
}

/// All to-dos: today and tomorrow, plus what's coming.
struct TodosSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text("To do").font(.syne(34)).foregroundStyle(pal.ink).padding(.top, 26)
                ForEach(0..<7, id: \.self) { off in
                    let dk = IL.add(IL.today, off)
                    let list = app.todos(dk)
                    if !list.isEmpty || off < 2 {
                        VStack(alignment: .leading, spacing: 0) {
                            SectionHead(title: IL.when(dk), trailing: list.isEmpty ? "nothing yet" : "\(list.filter { !$0.done }.count) left")
                            ForEach(list) { t in TodoRow(t: t) }
                        }
                    }
                }
                AddBar()
            }
            .padding(.horizontal, 24).padding(.bottom, 30)
        }
        .overlay(alignment: .bottom) { UndoBar().padding(.bottom, 8) }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: app.undo?.id)
    }
}
