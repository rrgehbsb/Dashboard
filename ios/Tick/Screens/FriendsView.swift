import SwiftUI

/// The same ruler, but the marks are trains and the words above them are your friends.
struct FriendsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var motor = RulerMotor(0, in: 0...1560, step: 1, bigStep: 60)
    @State private var set = ""            // which ride the ruler is showing
    @State private var adding = false
    @State private var person: Friends.Person? = nil

    struct Ride: Equatable {
        let dk: String, dir: String, lead: String, mine: TripPlan?
        static func == (a: Ride, b: Ride) -> Bool { a.dk == b.dk && a.dir == b.dir && a.mine?.pick == b.mine?.pick }
    }

    var body: some View {
        let f = app.friends
        TimelineView(.periodic(from: .now, by: 20)) { _ in
            let r = ride()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !f.loaded { ProgressView().tint(pal.dim).frame(maxWidth: .infinity).padding(.top, 120) }
                    else if f.me?.username.isEmpty ?? true { PickUsername().padding(.horizontal, Look.side).padding(.top, 60) }
                    else {
                        ForEach(f.incoming) { request($0) }
                        if let mine = r.mine { train(r, mine) }
                        people(r).padding(.horizontal, Look.side).padding(.top, r.mine == nil ? 40 : 12)
                        sharing.padding(.horizontal, Look.side).padding(.top, 34)
                    }
                    if f.failed { Text("Couldn’t reach your friends. Pull down to try again.").face(.small).foregroundStyle(pal.faint).padding(Look.side) }
                }
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .refreshable { await f.load(app, force: true) }
            .onAppear { place(r) }
            .onChange(of: r) { place(r) }
        }
        .sheet(isPresented: $adding) { AddFriend().sheetLook(pal, app) }
        .task {
            await f.load(app)
            for _ in 0..<20 where f.demoMode && f.trips.isEmpty {
                f.demoTrips(app)
                if f.trips.isEmpty { try? await Task.sleep(nanoseconds: 500_000_000) }
            }
        }
    }

    // MARK: the train you share

    /// Till 12:45 the way to school, then the way home, then the next school morning.
    private func ride() -> Ride {
        let t = IL.today, now = IL.nowMin
        if now < 765, let m = app.morning(t), now < m.pick.arrive + 60 { return Ride(dk: t, dir: "to", lead: "Your train", mine: m) }
        if let a = app.afternoon(t), now < a.pick.arrive { return Ride(dk: t, dir: "home", lead: "Train home", mine: a) }
        for i in 1...7 {
            let d = IL.add(t, i)
            if let m = app.morning(d) { return Ride(dk: d, dir: "to", lead: i == 1 ? "Tomorrow’s train" : "\(IL.dayLong[IL.weekday(d)])’s train", mine: m) }
        }
        return Ride(dk: IL.add(t, 1), dir: "to", lead: "", mine: nil)
    }
    private func place(_ r: Ride) {
        guard let m = r.mine else { return }
        let all = trains(r)
        motor.range = Double(all.first ?? 0)...Double(all.last ?? 1440)
        motor.stops = all.map(Double.init); motor.edges = motor.stops ?? []
        let k = r.dk + r.dir + "\(m.pick.train.dep)"
        if set != k { set = k; motor.place(Double(m.pick.train.dep)) }
    }
    /// Every train you could take, plus the ones friends are on.
    private func trains(_ r: Ride) -> [Int] {
        var s = Set(r.mine?.ways.map(\.train.dep) ?? [])
        for p in app.friends.people { if let l = app.friends.leg(p, r.dk, r.dir), let t = Friends.train(l) { s.insert(t) } }
        return s.sorted()
    }
    private func on(_ t: Int, _ r: Ride) -> [Friends.Person] {
        app.friends.people.filter { p in app.friends.leg(p, r.dk, r.dir).flatMap(Friends.train) == t }
    }

    private func train(_ r: Ride, _ mine: TripPlan) -> some View {
        let all = trains(r)
        let t = all.min { abs(Double($0) - motor.value) < abs(Double($1) - motor.value) } ?? mine.pick.train.dep
        let isMine = t == mine.pick.train.dep
        let sure = app.rideOk(r.dk, home: r.dir == "home") == t && isMine
        let way = mine.ways.first { $0.train.dep == t }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(isMine ? r.lead : "Train").face(.title).frame(maxWidth: .infinity, alignment: .leading)
                if !app.friends.people.isEmpty, isMine || way != nil {
                    Button { tap(r, mine, way, isMine: isMine, sure: sure) } label: {
                        Text(sure ? "I’m on it" : isMine ? "I’ll be on it" : "Join").face(.body, .semibold)
                            .foregroundStyle(sure ? pal.bg : pal.ink).padding(.horizontal, 18).frame(height: 44)
                    }
                    .glassEffect(sure ? .regular.tint(pal.ink).interactive() : .regular.interactive(), in: .capsule)
                    .animation(Look.quick, value: sure)
                }
            }
            .frame(minHeight: 46)
            .padding(.horizontal, Look.side)
            Text(IL.hhmm(t)).face(.number(min(150, (UIScreen.main.bounds.width - 2 * Look.side) / 2.66)))
                .contentTransition(.numericText()).animation(.snappy(duration: 0.2), value: t)
                .padding(.top, -14).padding(.leading, Look.side - 6)
            Text(who(t, r, isMine: isMine, way: way, mine: mine)).face(.body).foregroundStyle(pal.dim).fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44, alignment: .topLeading).padding(.horizontal, Look.side).padding(.top, -4)
            RulerFace(value: motor.value, perUnit: 4.6, step: 1, range: 0...1560, height: 118, base: 74, handHeight: 52,
                      mark: { u in all.contains(Int(u)) ? Mark(height: 38, opacity: 1, width: 3) : Mark(height: Int(u) % 5 == 0 ? 12 : 6, opacity: Int(u) % 5 == 0 ? 0.4 : 0.2, width: 1.5) },
                      label: { u in all.contains(Int(u)) ? IL.hhmm(Int(u)) : nil },
                      extra: { ctx, size, x in names(&ctx, size, x, r, all) })
                .rulerDrag(motor, perUnit: 4.6)
                .accessibilityElement().accessibilityLabel("Trains").accessibilityValue("\(IL.hhmm(t)). \(who(t, r, isMine: isMine, way: way, mine: mine))")
                .accessibilityAdjustableAction { d in
                    if let i = all.firstIndex(of: t) { motor.glide(to: Double(all[min(max(0, i + (d == .increment ? 1 : -1)), all.count - 1)])) }
                }
        }
        .padding(.top, 26)
    }
    private func names(_ ctx: inout GraphicsContext, _ size: CGSize, _ x: (Double) -> CGFloat, _ r: Ride, _ all: [Int]) {
        for t in all {
            let l = on(t, r).map(\.display)
            guard !l.isEmpty else { continue }
            let px = x(Double(t)), txt = l.count > 2 ? "\(l[0]) and \(l.count - 1) more" : l.joined(separator: ", ")
            let past = 11 * max(0, 1 - abs(px - Look.side) / 24) // steps aside for the hand
            ctx.draw(Text(txt).font(.system(size: 15, weight: .medium)).foregroundStyle(pal.ink), at: CGPoint(x: px - 1 + past, y: 24), anchor: .leading)
        }
    }
    private func who(_ t: Int, _ r: Ride, isMine: Bool, way: Way?, mine: TripPlan) -> String {
        let l = on(t, r), n = l.map(\.display)
        let sure = l.filter { app.friends.confirmed($0, r.dk, r.dir) }.map(\.display)
        var s = n.isEmpty ? (app.friends.people.isEmpty ? "Add a friend to see who’s on your train." : "None of your friends are on it.") : "\(list(n)) \(n.count == 1 ? "is" : "are") on it."
        if !n.isEmpty && sure.count < n.count { s = sure.isEmpty ? "\(list(n)), if they stick to the plan." : "\(list(sure)) for sure, \(list(n.filter { !sure.contains($0) })) maybe." }
        if let w = way, !isMine {
            let d = w.arrive - mine.times.start
            s += r.dir == "to" ? " You’d leave at \(IL.hhmm(w.leave))\(d > mine.times.lateOK ? " and be \(d) min late" : "")." : " You’d be home \(IL.hhmm(w.arrive))."
        }
        return s
    }
    private func list(_ n: [String]) -> String { n.count < 2 ? n.first ?? "" : n.dropLast().joined(separator: ", ") + " and " + n.last! }

    private func tap(_ r: Ride, _ plan: TripPlan, _ way: Way?, isMine: Bool, sure: Bool) {
        Buzz.done()
        if !app.shareTrip { app.setShareTrip(true) }
        if isMine { app.setRideOk(r.dk, home: r.dir == "home", train: sure ? nil : plan.pick.train.dep) }
        else if let w = way { app.choose(w, in: plan); app.setRideOk(r.dk, home: r.dir == "home", train: w.train.dep) }
    }

    // MARK: your friends

    private func people(_ r: Ride) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(app.friends.people) { p in
                let s = app.friends.status(p, dk: r.dk, dir: r.dir)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.display).face(.body).foregroundStyle(pal.faint)
                    Text(s.text).face(.lead, s.live ? .semibold : .regular).foregroundStyle(s.live ? pal.ink : pal.dim).fixedSize(horizontal: false, vertical: true)
                    if !s.note.isEmpty { Text(s.note).face(.small).foregroundStyle(pal.faint) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12).contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                .contextMenu {
                    Text("@" + p.username)
                    Button("Remove friend", systemImage: "person.badge.minus", role: .destructive) { Task { try? await app.friends.remove(p, app: app) } }
                }
            }
            ForEach(app.friends.outgoing) { p in
                Text("Waiting for @\(p.username)").face(.body).foregroundStyle(pal.faint).frame(minHeight: 44)
                    .contextMenu { Button("Take it back", role: .destructive) { Task { try? await app.friends.remove(p, app: app) } } }
            }
            Button { adding = true } label: { Text("Add a friend").face(.lead).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading) }.buttonStyle(PressRow())
        }
    }

    private func request(_ p: Friends.Person) -> some View {
        HStack(spacing: 10) {
            Text("\(p.display) wants to be friends").face(.lead).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("No") { Task { try? await app.friends.remove(p, app: app) } }.face(.body).foregroundStyle(pal.faint).frame(minWidth: 44, minHeight: 44)
            Button { Buzz.done(); Task { try? await app.friends.accept(p, app: app) } } label: { Text("Yes").face(.body, .semibold).foregroundStyle(pal.ink).padding(.horizontal, 18).frame(height: 44) }
                .glassEffect(.regular.interactive(), in: .capsule)
        }
        .padding(.horizontal, Look.side).padding(.top, 20)
    }

    private var sharing: some View {
        VStack(alignment: .leading, spacing: 0) {
            SwitchLine(label: "Friends see my trains", note: "Your plan for the week, times only.", on: app.shareTrip) { app.setShareTrip($0); RideWatch.shared.refresh() }
            SwitchLine(label: "Tell them when I’m on the bus", note: app.autoRide && !RideWatch.shared.allowed && !app.demo
                       ? "Set location to Always in Settings, Tick, so it works while Tick is closed."
                       : "By itself, even with Tick closed. School days only. They see the words, never a map.", on: app.autoRide) { app.setAutoRide($0) }
        }
    }
}

struct PickUsername: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var text = ""
    @State private var problem = ""
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Pick a username").face(.title)
            Text("Friends add you by it.").face(.body).foregroundStyle(pal.dim).padding(.top, 4)
            TextField("", text: $text, prompt: Text("name").foregroundStyle(pal.hair)).face(.number(48))
                .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done).onSubmit(save).padding(.vertical, 22)
            if !problem.isEmpty { Text(problem).face(.body).padding(.bottom, 14).fixedSize(horizontal: false, vertical: true) }
            Button(busy ? "Saving" : "That’s me", action: save).buttonStyle(MainButton()).disabled(busy || text.isEmpty)
        }
    }
    private func save() {
        guard !busy, !text.isEmpty else { return }
        busy = true; problem = ""
        Task {
            do { try await app.friends.setUsername(text, name: app.name == "You" ? "" : app.name); Buzz.done() } catch { problem = error.localizedDescription }
            busy = false
        }
    }
}

struct AddFriend: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var text = ""
    @State private var said = ""
    @State private var busy = false
    @FocusState private var focus: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Add a friend").face(.title)
            Text("Yours is @\(app.friends.me?.username ?? "")").face(.body).foregroundStyle(pal.dim).padding(.top, 4)
            TextField("", text: $text, prompt: Text("username").foregroundStyle(pal.hair)).face(.number(48))
                .textInputAutocapitalization(.never).autocorrectionDisabled().focused($focus).submitLabel(.send).onSubmit(ask).padding(.vertical, 20)
            Text(said.isEmpty ? "They get a question in Friends. When they say yes, you see each other’s trains." : said).face(.body).foregroundStyle(said.isEmpty ? pal.faint : pal.ink)
                .fixedSize(horizontal: false, vertical: true).padding(.bottom, 18)
            Button(busy ? "Asking" : "Ask", action: ask).buttonStyle(MainButton()).disabled(busy || text.isEmpty)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Look.side).padding(.top, 40)
        .presentationDetents([.height(360), .large])
        .onAppear { focus = true }
    }
    private func ask() {
        guard !busy, !text.isEmpty else { return }
        if app.demo { said = "Sample data: nothing is sent."; return }
        busy = true
        Task {
            do { said = try await app.friends.add(text, app: app); text = ""; Buzz.done() } catch { said = error.localizedDescription }
            busy = false
        }
    }
}
