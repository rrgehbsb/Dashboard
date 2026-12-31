import Foundation
import Observation
import SwiftUI

/// What Tape and Tank have in common: the shared sign-in, the synced rows, the look, undo.
/// (Tick has the same rules in its own AppModel.)
@MainActor @Observable
class Base {
    let supa = Supa()
    let demo = UserDefaults.standard.bool(forKey: "demo")
    private(set) var signedIn = false
    private(set) var rows: [String: CloudRow] = [:]
    /// The first pull after opening is done.
    private(set) var fresh = false
    var light: Bool { didSet { Box.defaults.set(light, forKey: "light") } }
    var undo: UndoItem?
    @ObservationIgnored private var undoTask: Task<Void, Never>?
    @ObservationIgnored private var poll: Task<Void, Never>?

    /// The rows this app reads (uid:<area>).
    var areas: [String] { [] }

    init() {
        light = UserDefaults.standard.object(forKey: "tick.light") as? Bool ?? Box.defaults.bool(forKey: "light")
        if demo { started() } else if supa.session != nil { begin() }
    }

    func row(_ area: String) -> CloudRow? { rows[area] }
    /// A row that isn't always loaded (one month of lessons).
    func open(_ area: String, demo d: [String: JSON] = [:]) -> CloudRow {
        if let r = rows[area] { return r }
        let r = CloudRow(area: area, supa: demo ? nil : supa, demo: demo ? d : nil)
        rows[area] = r
        return r
    }
    func sample(_ area: String, _ d: [String: JSON]) { rows[area] = CloudRow(area: area, supa: nil, demo: d) }

    // MARK: for the apps to fill in

    /// Signed in (or demo): the rows are there, load your own things.
    func started() {}
    /// Signed out, on purpose or because the account is gone.
    func stopped() {}
    /// Everything was just fetched.
    func pulled() async {}

    // MARK: session

    private func begin() {
        for a in areas { rows[a] = CloudRow(area: a, supa: supa) }
        signedIn = true
        started()
    }
    private func end() {
        poll?.cancel()
        rows = [:]; signedIn = false; fresh = false; undo = nil
        stopped()
    }
    func signIn(email: String, password: String) async throws {
        try await supa.signIn(email: email, password: password)
        begin()
        await wake()
    }
    func signUp(name: String, email: String, password: String) async throws {
        try await supa.signUp(name: name, email: email, password: password)
        begin()
        // the same first settings the website writes for a new account
        try? await supa.patchRow("settings", ["name": .str(name), "ui": "tick", "v3Archive": 1, "setupDone": true, "lang": "en",
                                              "_pushAt": .num((Date().timeIntervalSince1970 * 1000).rounded())])
        try? await supa.patchRow("_migrated", ["done": true, "newUser": true, "at": .str(ISO8601DateFormatter().string(from: Date()))])
        await wake()
    }
    func signOut() {
        Task { await flush(); supa.signOut(); end() }
    }

    /// Opened, or came back: take over a sign-in made in another of the apps, fetch everything.
    func wake() async {
        guard !demo else { fresh = true; await pulled(); return }
        switch supa.adopt() {
        case .same: if !signedIn, supa.session != nil { begin() }
        case .signedIn: end(); begin()
        case .signedOut: end()
        }
        guard signedIn else { return }
        if !(await supa.accountExists()) {
            let uid = supa.uid
            supa.forget(); end()
            // that account is gone: so is this phone's copy of its rows, or it would go back up
            if let uid { try? FileManager.default.removeItem(at: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("rows/\(uid)", isDirectory: true)) }
            return
        }
        await pull()
        fresh = true
        await pulled()
        poll?.cancel()
        poll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                guard let self, !Task.isCancelled else { return }
                await self.pull()
                await self.pulled()
            }
        }
    }
    func sleep() { poll?.cancel(); Task { await flush() } }

    func pull() async {
        guard !demo else { return }
        await withTaskGroup(of: Void.self) { g in
            for r in rows.values { g.addTask { await r.pull() } }
        }
    }
    func flush() async { for r in rows.values { await r.flush() } }

    var name: String {
        let n = rows["settings"]?.get("name")?.string ?? ""
        return n.isEmpty ? "You" : n
    }

    // MARK: undo

    struct UndoItem: Identifiable {
        let id = UUID()
        let text: String
        let run: () -> Void
    }
    func offerUndo(_ text: String, _ run: @escaping () -> Void) {
        let u = UndoItem(text: text, run: run)
        undo = u
        undoTask?.cancel()
        undoTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, self?.undo?.id == u.id else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.undo = nil }
        }
    }
    func runUndo() {
        guard let u = undo else { return }
        u.run(); undo = nil
        Buzz.tap()
    }

    nonisolated static func newId() -> String {
        String(Int(Date().timeIntervalSince1970 * 1000), radix: 36) + String(UUID().uuidString.prefix(4)).lowercased()
    }
    nonisolated static var ms: Double { (Date().timeIntervalSince1970 * 1000).rounded() }
}
