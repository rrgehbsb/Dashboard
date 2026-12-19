import SwiftUI

/// Friends: who's on which train (tomorrow's ride, or today's until you're home), and
/// where they are, but only from what they really share. A plan is always called a plan.
struct FriendsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var adding = false
    @State private var alert: (Friends.Person, Int)? = nil
    @State private var userText = ""
    @State private var userMsg = ""
    @State private var busy = false

    struct Ride { let dk: String; let dir: String; let title: String; let mine: TripPlan? }

    var body: some View {
        let f = app.friends
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    PageHeader(title: "Friends", sub: names(f.people)).padding(.top, 8)
                    if !f.loaded {
                        ProgressView().tint(pal.sub).padding(.top, 30)
                    } else if f.me == nil || (f.me?.username.isEmpty ?? true) {
                        pickUsername.padding(.top, 22)
                    } else {
                        requests.padding(.top, 18)
                        if let a = alert { switchAlert(a.0, a.1).padding(.top, 18) }
                        let r = ride()
                        rideSection(r).padding(.top, 22)
                        nowSection(r).padding(.top, 28)
                    }
                    if f.failed {
                        Text("Couldn’t reach friends just now. Pull down to try again.").font(.geist(14)).foregroundStyle(pal.faint).padding(.top, 14)
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 30)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .refreshable { await f.load(app, force: true) }
        }
        .sheet(isPresented: $adding) { AddFriend().environment(app).environment(\.pal, pal).tickSheet(pal) }
        .task {
            await f.load(app)
            for _ in 0..<20 where f.demoMode && f.trips.isEmpty {
                f.demoTrips(app)
                if f.trips.isEmpty { try? await Task.sleep(nanoseconds: 500_000_000) }
            }
            checkSwitches()
        }
        .onChange(of: f.trips.count) { _, _ in checkSwitches() }
    }

    private func names(_ p: [Friends.Person]) -> String {
        let n = p.map(\.display)
        switch n.count {
        case 0: return ""
        case 1: return n[0]
        case 2, 3: return n.dropLast().joined(separator: ", ") + " and " + n.last!
        default: return n.prefix(2).joined(separator: ", ") + " and \(n.count - 2) more"
        }
    }

    // MARK: username first (friends add you by it)

    private var pickUsername: some View {
        VStack(alignment: .leading, spacing: 0) {
            BigSentence(text: "Pick a username.", size: 34, color: UIColor(pal.ink))
            Text("Friends add you by it. Letters, numbers, _ or . (3 to 20).").font(.geist(16)).foregroundStyle(pal.sub)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            HStack(spacing: 6) {
                Text("@").font(.geist(20, .medium)).foregroundStyle(pal.faint)
                TextField("", text: $userText, prompt: Text("tom.k").foregroundStyle(pal.faint))
                    .font(.geist(20, .medium)).foregroundStyle(pal.ink)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.done).onSubmit { saveUser() }
            }
            .padding(.vertical, 8)
            .overlay(alignment: .bottom) { Rectangle().fill(userText.isEmpty ? pal.line : Palette.accent).frame(height: 2) }
            .padding(.top, 16)
            if !userMsg.isEmpty { Text(userMsg).font(.geist(14)).foregroundStyle(Palette.accent).padding(.top, 8).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 14) {
                BigLinkButton(title: busy ? "Saving" : "Save") { saveUser() }.disabled(busy)
                if busy { ProgressView().tint(pal.sub) }
            }
            .padding(.top, 14)
        }
    }

    private func saveUser() {
        guard !busy else { return }
        busy = true; userMsg = ""
        Task {
            do { try await app.friends.setUsername(userText, name: app.name == "You" ? "" : app.name) }
            catch { userMsg = error.localizedDescription }
            busy = false
        }
    }

    // MARK: requests

    @ViewBuilder
    private var requests: some View {
        let f = app.friends
        if !f.incoming.isEmpty || !f.outgoing.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(f.incoming) { p in
                    HStack(spacing: 12) {
                        face(p, size: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(p.display) wants to be friends").font(.geist(15, .semibold)).foregroundStyle(pal.ink).fixedSize(horizontal: false, vertical: true)
                            Text("@\(p.username)").font(.geist(13)).foregroundStyle(pal.sub)
                        }
                        Spacer(minLength: 6)
                        Button { Task { try? await f.accept(p, app: app) } } label: {
                            Text("Yes").font(.geist(15, .bold)).foregroundStyle(pal.ink).underline(color: Palette.accent).frame(minWidth: 44, minHeight: 44)
                        }.buttonStyle(.plain)
                        Button { Task { try? await f.remove(p, app: app) } } label: {
                            Text("No").font(.geist(15)).foregroundStyle(pal.faint).frame(minWidth: 44, minHeight: 44)
                        }.buttonStyle(.plain)
                    }
                    .padding(.vertical, 6)
                    .overlay(alignment: .bottom) { Hairline() }
                }
                ForEach(f.outgoing) { p in
                    Text("Waiting for @\(p.username) to say yes").font(.geist(14)).foregroundStyle(pal.faint)
                        .frame(minHeight: 36, alignment: .leading)
                        .contextMenu { Button("Cancel the request", role: .destructive) { Task { try? await f.remove(p, app: app) } } }
                }
            }
        }
    }

    // MARK: a friend switched trains

    private func checkSwitches() {
        let f = app.friends, r = ride()
        var seen = UserDefaults.standard.dictionary(forKey: "tick.seenTrains") as? [String: Int] ?? [:]
        let mine = r.mine?.pick.train.dep
        for p in f.people {
            guard let leg = f.leg(p, r.dk, r.dir), let t = Friends.train(leg) else { continue }
            let k = "\(p.id)|\(r.dk)|\(r.dir)"
            if let old = seen[k], old != t, t != mine { alert = (p, t) }
            if app.demo, alert == nil, p == f.people.first, t != mine { alert = (p, t) }
            seen[k] = t
        }
        seen = seen.filter { $0.key.split(separator: "|").count == 3 && String($0.key.split(separator: "|")[1]) >= IL.add(IL.today, -1) }
        if !app.demo { UserDefaults.standard.set(seen, forKey: "tick.seenTrains") }
    }

    private func switchAlert(_ p: Friends.Person, _ t: Int) -> some View {
        let r = ride()
        let others = app.friends.people.filter { $0 != p && app.friends.leg($0, r.dk, r.dir).flatMap(Friends.train) == t }.map(\.display)
        return HStack(spacing: 12) {
            face(p, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(p.display) switched to the \(IL.hhmm(t))").font(.geist(15, .semibold)).foregroundStyle(pal.ink).fixedSize(horizontal: false, vertical: true)
                Text(others.isEmpty ? "Their plan for \(r.dir == "to" ? (r.dk == IL.today ? "this morning" : IL.whenMid(r.dk)) : "the way home")" : "\(others.joined(separator: " and ")) \(others.count == 1 ? "is" : "are") on it too")
                    .font(.geist(13)).foregroundStyle(pal.sub).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            if r.mine?.ways.contains(where: { $0.train.dep == t }) == true {
                Button { join(t, r); alert = nil } label: {
                    Text("Join").font(.geist(15, .bold)).foregroundStyle(pal.ink).underline(color: Palette.accent).frame(minHeight: 40)
                }.buttonStyle(.plain)
            }
            Button { withAnimation { alert = nil } } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(pal.faint).frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stay on my train")
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(app.light ? Color(hex: 0xFFF1EA) : Color(hex: 0x24160F), in: RoundedRectangle(cornerRadius: 16))
        .transition(.opacity)
    }

    // MARK: the ride

    /// Before 12:45 the way to school, then the way home, then the next school morning.
    private func ride() -> Ride {
        let t = IL.today, now = IL.nowMin
        if now < 12 * 60 + 45, let m = app.morning(t), now < m.pick.arrive + 60 { return Ride(dk: t, dir: "to", title: "This morning’s ride", mine: m) }
        if let a = app.afternoon(t), now < a.pick.arrive { return Ride(dk: t, dir: "home", title: "Ride home · today", mine: a) }
        for i in 1...7 {
            let d = IL.add(t, i)
            if let m = app.morning(d) {
                return Ride(dk: d, dir: "to", title: i == 1 ? "Tomorrow’s ride · \(IL.dayLong[IL.weekday(d)])" : "\(IL.dayLong[IL.weekday(d)])’s ride", mine: m)
            }
        }
        return Ride(dk: IL.add(t, 1), dir: "to", title: "Tomorrow’s ride", mine: nil)
    }

    private func join(_ train: Int, _ r: Ride) {
        guard let plan = r.mine, let w = plan.ways.first(where: { $0.train.dep == train }) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        app.choose(w, in: plan)
        app.setRideOk(r.dk, home: r.dir == "home", train: train)
    }

    @ViewBuilder
    private func rideSection(_ r: Ride) -> some View {
        let f = app.friends
        let myTrain = r.mine?.pick.train.dep
        let confirmed = myTrain != nil && app.rideOk(r.dk, home: r.dir == "home") == myTrain
        let groups = trainGroups(r, mine: myTrain)
        let times = groups.keys.sorted()
        let parts = r.title.components(separatedBy: " · ")
        VStack(alignment: .leading, spacing: 0) {
            (Text(parts[0]).font(.geist(15, .semibold)).foregroundStyle(pal.ink)
             + Text(parts.count > 1 ? " · " + parts[1] : "").font(.geist(15)).foregroundStyle(pal.faint))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 10)
                .overlay(alignment: .bottom) { Hairline() }
            if f.people.isEmpty {
                Text("Add a friend from your school to see who’s on your train.").font(.geist(15)).foregroundStyle(pal.sub)
                    .fixedSize(horizontal: false, vertical: true).padding(.vertical, 14)
            } else if times.isEmpty {
                Text("No one has shared a plan for this ride yet.").font(.geist(15)).foregroundStyle(pal.sub)
                    .fixedSize(horizontal: false, vertical: true).padding(.vertical, 14)
            }
            ForEach(times, id: \.self) { t in
                let mine = t == myTrain
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(IL.hhmm(t)).font(.mono(20)).foregroundStyle(mine ? Palette.accent : pal.ink)
                        Text("train").font(.geist(13)).foregroundStyle(pal.faint)
                    }
                    .frame(width: 64, alignment: .leading)
                    VStack(alignment: .leading, spacing: 8) {
                        FlowRow(spacing: 14, lineSpacing: 8) {
                            if mine { chip(name: "You", initial: String(app.name.prefix(1)).uppercased(), color: pal.ink, ok: confirmed) }
                            ForEach(groups[t] ?? []) { p in
                                chip(name: p.display, initial: p.initial, color: Color(hex: f.color(p)), ok: f.confirmed(p, r.dk, r.dir))
                            }
                        }
                        if r.mine != nil && (mine || r.mine!.ways.contains { $0.train.dep == t }) {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                    if mine { app.setRideOk(r.dk, home: r.dir == "home", train: confirmed ? nil : t) } else { join(t, r) }
                                }
                            } label: {
                                Text(mine ? (confirmed ? "Confirmed · tap to undo" : "Confirm this train") : "Switch to this train")
                                    .font(.geist(15, .bold)).foregroundStyle(mine && confirmed ? pal.faint : pal.ink)
                                    .underline(!(mine && confirmed), color: Palette.accent)
                                    .frame(minHeight: 40).contentShape(Rectangle())
                            }
                            .buttonStyle(PushStyle())
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 14)
                .overlay(alignment: .bottom) { Hairline() }
            }
            if !f.people.isEmpty {
                Text("Orange tick: they confirmed. No tick: it’s only what the app planned for them. Changes show up within a few seconds when you’re both online.")
                    .font(.geist(13)).foregroundStyle(pal.faint).lineSpacing(2).padding(.top, 8).fixedSize(horizontal: false, vertical: true)
            }
            if !app.shareTrip {
                HStack(alignment: .center, spacing: 12) {
                    Text("Your friends can’t see your trains yet.").font(.geist(15)).foregroundStyle(pal.sub).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    Button { app.setShareTrip(true) } label: {
                        Text("Share them").font(.geist(15, .bold)).foregroundStyle(pal.ink).underline(color: Palette.accent).frame(minHeight: 44)
                    }.buttonStyle(.plain)
                }
                .padding(.top, 10)
            }
        }
    }

    /// Friends by the train they plan to take (yours is always there).
    private func trainGroups(_ r: Ride, mine: Int?) -> [Int: [Friends.Person]] {
        var groups: [Int: [Friends.Person]] = [:]
        for p in app.friends.people {
            if let l = app.friends.leg(p, r.dk, r.dir), let t = Friends.train(l) { groups[t, default: []].append(p) }
        }
        if let mine, groups[mine] == nil { groups[mine] = [] }
        return groups
    }

    private func chip(name: String, initial: String, color: Color, ok: Bool) -> some View {
        HStack(spacing: 6) {
            Text(initial).font(.geist(12, .bold)).foregroundStyle(Color(hex: 0x111111))
                .frame(width: 28, height: 28).background(color, in: Circle())
                .overlay(alignment: .bottomTrailing) {
                    if ok {
                        Image(systemName: "checkmark").font(.system(size: 7, weight: .black)).foregroundStyle(Color(hex: 0x111111))
                            .frame(width: 14, height: 14).background(Palette.accent, in: Circle())
                            .overlay(Circle().stroke(pal.bg, lineWidth: 2))
                            .offset(x: 3, y: 3)
                            .transition(.scale)
                    }
                }
            Text(name).font(.geist(15, .medium)).foregroundStyle(pal.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name + (ok ? ", confirmed" : ", planned"))
    }

    private func face(_ p: Friends.Person, size: CGFloat) -> some View {
        Text(p.initial).font(.geist(size * 0.38, .bold)).foregroundStyle(Color(hex: 0x111111))
            .frame(width: size, height: size).background(Color(hex: app.friends.color(p)), in: Circle())
    }

    // MARK: right now

    private func nowSection(_ r: Ride) -> some View {
        let f = app.friends
        return VStack(alignment: .leading, spacing: 0) {
            Text("Right now").font(.geist(15, .semibold)).foregroundStyle(pal.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 10)
                .overlay(alignment: .bottom) { Hairline() }
            ForEach(f.people) { p in personRow(p, r) }
            Button { adding = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus").font(.system(size: 17, weight: .bold))
                    Text("Add a friend").font(.geist(16))
                }
                .foregroundStyle(pal.faint)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if app.shareTrip {
                SwitchRow(label: "Share my trains with friends", note: "Your planned buses and trains, times only. Never where you are.", isOn: true) { app.setShareTrip($0) }
                    .padding(.top, 8)
            }
        }
    }

    private func personRow(_ p: Friends.Person, _ r: Ride) -> some View {
        let f = app.friends
        let live = f.live(p)
        let leg = f.leg(p, r.dk, r.dir)
        let plan = leg.map { "Plan: " + Friends.planText($0, dir: r.dir) + "." } ?? "No trip shared."
        let status: String = {
            if let live {
                return (live.place.map { $0 + "." } ?? "Sharing where they are, away from the stations and school.") + (leg.map { " Plan: " + Friends.planText($0, dir: r.dir) + "." } ?? "")
            }
            return plan + (leg != nil ? " Not sharing where they are." : "")
        }()
        // the journey line: Home · Bus · Train · Bus · School (the other way round going home)
        let slot: Int? = live?.stage.map { st in
            r.dir == "to" ? [0, 1, 2, 3, 4, 5, 6, 8][st] : [8: 0, 7: 0, 5: 3, 3: 5, 0: 8][st] ?? 0
        }
        let labels = r.dir == "to" ? ["Home", "Bus", "Train", "Bus", "School"] : ["School", "Bus", "Train", "Bus", "Home"]
        let green = Color(hex: 0x34D399)
        return HStack(alignment: .top, spacing: 14) {
            face(p, size: 40)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(p.display).font(.geist(16, .semibold)).foregroundStyle(pal.ink)
                    Spacer()
                    if let live {
                        HStack(spacing: 6) {
                            Circle().fill(green).frame(width: 8, height: 8)
                            Text("Live · \(live.ago == 0 ? "just now" : "\(live.ago) min ago")").font(.geist(13, .semibold)).foregroundStyle(green)
                        }
                    } else {
                        Text("Plan").font(.geist(13, .semibold)).foregroundStyle(pal.faint)
                    }
                }
                Text(status).font(.geist(14)).foregroundStyle(pal.sub).lineSpacing(2).padding(.top, 2)
                    .fixedSize(horizontal: false, vertical: true)
                if leg != nil || live != nil {
                    HStack(spacing: 0) {
                        ForEach(0..<9, id: \.self) { k in
                            let lit = slot.map { k <= $0 } ?? false
                            let at = slot == k, node = k % 2 == 0
                            ZStack {
                                Rectangle().fill(lit ? green : pal.line).frame(height: 2)
                                if at || node {
                                    Circle().fill(at ? green : (lit ? green : pal.line)).frame(width: at ? 12 : 7, height: at ? 12 : 7)
                                }
                            }
                            .frame(maxWidth: .infinity).frame(height: 14)
                        }
                    }
                    .padding(.top, 8)
                    .accessibilityHidden(true)
                    HStack {
                        ForEach(labels.indices, id: \.self) { i in
                            Text(labels[i]).font(.geist(12)).foregroundStyle(pal.faint)
                            if i < labels.count - 1 { Spacer(minLength: 2) }
                        }
                    }
                    .padding(.top, 3)
                    .accessibilityHidden(true)
                }
            }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Hairline() }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .contextMenu {
            Text("@\(p.username)")
            Button("Remove friend", systemImage: "person.badge.minus", role: .destructive) { Task { try? await f.remove(p, app: app) } }
        }
    }
}

/// Add a friend by their username.
struct AddFriend: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var msg = ""
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BigSentence(text: "Add a friend", size: 32, color: UIColor(pal.ink)).padding(.top, 26)
            Text("Ask for their username. Yours is @\(app.friends.me?.username ?? "").").font(.geist(15)).foregroundStyle(pal.sub)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            HStack(spacing: 6) {
                Text("@").font(.geist(20, .medium)).foregroundStyle(pal.faint)
                TextField("", text: $text, prompt: Text("their.username").foregroundStyle(pal.faint))
                    .font(.geist(20, .medium)).foregroundStyle(pal.ink)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($focused)
                    .submitLabel(.send).onSubmit { go() }
            }
            .padding(.vertical, 8)
            .overlay(alignment: .bottom) { Rectangle().fill(text.isEmpty ? pal.line : Palette.accent).frame(height: 2) }
            .padding(.top, 18)
            if !msg.isEmpty { Text(msg).font(.geist(15)).foregroundStyle(pal.sub).padding(.top, 10).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 14) {
                BigLinkButton(title: busy ? "Asking" : "Ask") { go() }.disabled(busy || text.isEmpty)
                if busy { ProgressView().tint(pal.sub) }
            }
            .padding(.top, 14)
            Text("They see your request in Friends. Once they say yes, you see each other’s planned trains (if you both share them).")
                .font(.geist(13)).foregroundStyle(pal.faint).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            Spacer()
        }
        .padding(.horizontal, 24)
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }

    private func go() {
        guard !busy, !text.isEmpty else { return }
        if app.demo { msg = "Demo: nothing is sent."; return }
        busy = true; msg = ""
        Task {
            do { msg = try await app.friends.add(text, app: app); text = "" }
            catch { msg = error.localizedDescription }
            busy = false
        }
    }
}
