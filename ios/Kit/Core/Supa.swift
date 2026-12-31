import Foundation
import Security

/// The same Supabase project as the website, called directly (no extra libraries).
/// Only the public key is in the app; anything secret stays in the website's api/.
/// Tick, Tape and Tank share one sign-in through the iPhone's keychain: sign in once, in any
/// of them. Because they share it, a refresh always starts from the newest copy in the keychain.
@MainActor
final class Supa {
    nonisolated static let base = pretend ?? URL(string: "https://mtuoqwbrujxutofhyahb.supabase.co")!
    static let key = "sb_publishable_tYgBycEksvhfB-2sBenWHA_dLTeVO9F"
    nonisolated static let site = pretend ?? URL(string: "https://y-tdashh1-black.vercel.app")!
    /// Test builds can talk to the pretend server on the Mac instead (tools/pretend.js): -server http://localhost:5190
    nonisolated static let pretend: URL? = {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "server").flatMap { URL(string: $0) }
        #else
        return nil
        #endif
    }()

    struct Session: Codable {
        var access: String
        var refresh: String
        var expires: Double
        var uid: String
        var email: String
    }
    struct Failure: LocalizedError {
        let message: String
        var code: String? = nil
        var errorDescription: String? { message }
    }

    private(set) var session: Session?
    private var refreshing: Task<Session, Error>?
    private var patchRPC: Bool? = nil

    init() { session = Keychain.load() }

    var uid: String? { session?.uid }

    // MARK: auth

    func signIn(email: String, password: String) async throws {
        do {
            session = try await token(["email": email, "password": password], grant: "password")
        } catch let f as Failure where f.code == "email_not_confirmed" {
            // older accounts that never confirmed their email: the website fixes them
            _ = try await account(["action": "confirm", "email": email, "password": password], token: nil)
            session = try await token(["email": email, "password": password], grant: "password")
        }
        Keychain.save(session)
    }

    /// Same as the website: the account is made by /api/account (no email to confirm).
    func signUp(name: String, email: String, password: String) async throws {
        _ = try await account(["action": "signup", "email": email, "password": password, "name": name], token: nil)
        try await signIn(email: email, password: password)
    }

    func signOut() {
        if let t = session?.access {
            var r = URLRequest(url: Self.base.appendingPathComponent("auth/v1/logout"))
            r.httpMethod = "POST"
            r.setValue(Self.key, forHTTPHeaderField: "apikey")
            r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: r).resume()
        }
        session = nil
        Keychain.save(nil)
    }

    private func token(_ body: [String: String], grant: String) async throws -> Session {
        var comps = URLComponents(url: Self.base.appendingPathComponent("auth/v1/token"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "grant_type", value: grant)]
        var r = URLRequest(url: comps.url!)
        r.httpMethod = "POST"
        r.setValue(Self.key, forHTTPHeaderField: "apikey")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        r.timeoutInterval = 15
        let (d, resp) = try await net(r)
        let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let at = j["access_token"] as? String, let rt = j["refresh_token"] as? String,
              let user = j["user"] as? [String: Any], let id = user["id"] as? String else {
            let code = (j["error_code"] as? String) ?? (j["code"] as? String) ?? (j["error"] as? String)
            let msg = (j["msg"] as? String) ?? (j["error_description"] as? String) ?? (j["message"] as? String) ?? ""
            if code == "email_not_confirmed" || msg.lowercased().contains("not confirmed") { throw Failure(message: msg, code: "email_not_confirmed") }
            if code == "invalid_credentials" || code == "invalid_grant" || msg.lowercased().contains("invalid") {
                throw Failure(message: grant == "password" ? "That email and password don’t match." : "Please sign in again.", code: "invalid")
            }
            throw Failure(message: msg.isEmpty ? "Couldn’t sign in right now. Try again." : msg, code: code)
        }
        let exp = (j["expires_at"] as? Double) ?? (Date().timeIntervalSince1970 + ((j["expires_in"] as? Double) ?? 3600))
        return Session(access: at, refresh: rt, expires: exp, uid: id, email: (user["email"] as? String) ?? "")
    }

    private func account(_ body: [String: String], token: String?) async throws -> [String: Any] {
        var r = URLRequest(url: Self.site.appendingPathComponent("api/account"))
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        r.timeoutInterval = 20
        let (d, resp) = try await net(r)
        let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        if (resp as? HTTPURLResponse)?.statusCode ?? 500 >= 300 || (j["ok"] as? Bool) == false {
            throw Failure(message: (j["error"] as? String) ?? "Couldn’t do that right now. Try again in a minute.", code: j["code"] as? String)
        }
        return j
    }

    /// Take over a sign-in one of the other apps made or renewed. Returns false when the
    /// phone has no sign-in at all any more (signed out in another app).
    @discardableResult
    func adopt() -> Shared {
        let was = session?.uid
        if let k = Keychain.load() {
            if was != k.uid || k.expires > (session?.expires ?? 0) { session = k }
            return was == k.uid ? .same : .signedIn
        }
        guard was != nil, Keychain.isEmpty else { return .same }
        session = nil
        return .signedOut
    }
    enum Shared { case same, signedIn, signedOut }

    /// A token that's good for at least another minute (refreshed if needed).
    func validToken() async throws -> String {
        guard session != nil else { throw Failure(message: "Signed out", code: "signed_out") }
        if let k = Keychain.load(), k.uid == session?.uid, k.expires > (session?.expires ?? 0) { session = k }
        if let s = session, s.expires - Date().timeIntervalSince1970 > 60 { return s.access }
        if let t = refreshing { return try await t.value.access }
        let t = Task { try await self.renew() }
        refreshing = t
        defer { refreshing = nil }
        let ns = try await t.value
        session = ns
        return ns.access
    }

    /// Only one of our apps renews at a time: the others wait for its result in the keychain.
    private func renew() async throws -> Session {
        guard let s = session else { throw Failure(message: "Signed out", code: "signed_out") }
        let mark = "supa.renewing"
        for _ in 0..<16 {
            let at = Box.defaults.double(forKey: mark)
            guard Date().timeIntervalSince1970 - at < 8 else { break }
            try? await Task.sleep(nanoseconds: 500_000_000)
            if let k = Keychain.load(), k.uid == s.uid, k.refresh != s.refresh, k.expires - Date().timeIntervalSince1970 > 60 { return k }
        }
        Box.defaults.set(Date().timeIntervalSince1970, forKey: mark)
        defer { Box.defaults.removeObject(forKey: mark) }
        do {
            let ns = try await token(["refresh_token": s.refresh], grant: "refresh_token")
            Keychain.save(ns)
            return ns
        } catch let f as Failure where f.code == "invalid" {
            // maybe another app renewed it a moment ago: use that one instead of signing out
            if let k = Keychain.load(), k.uid == s.uid, k.refresh != s.refresh {
                if k.expires - Date().timeIntervalSince1970 > 60 { return k }
                let ns = try await token(["refresh_token": k.refresh], grant: "refresh_token")
                Keychain.save(ns)
                return ns
            }
            session = nil
            Keychain.save(nil)
            throw f
        }
    }

    /// Does this account still exist? (false after the account is deleted, e.g. a reset.)
    /// Offline or server trouble counts as yes, so a bad connection never signs you out.
    func accountExists() async -> Bool {
        for attempt in 0..<2 {
            guard session != nil else { return false }
            let tok: String
            do { tok = try await validToken() } catch { return session != nil }
            var r = URLRequest(url: Self.base.appendingPathComponent("auth/v1/user"))
            r.setValue(Self.key, forHTTPHeaderField: "apikey")
            r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            r.timeoutInterval = 12
            guard let (_, resp) = try? await URLSession.shared.data(for: r), let code = (resp as? HTTPURLResponse)?.statusCode else { return true }
            if code == 200 || code >= 500 || code == 429 { return true }
            if attempt == 0, var s = session { s.expires = 0; session = s; continue } // try once with a fresh token
            return false
        }
        return false
    }

    /// Forget the sign-in on this phone only (no network).
    func forget() {
        session = nil
        Keychain.save(nil)
    }

    // MARK: data (table app_state: key "<uid>:<area>", data jsonb)

    func rest(_ path: String, query: [URLQueryItem] = [], method: String = "GET", body: Data? = nil, prefer: String? = nil) async throws -> (Data, Int) {
        var comps = URLComponents(url: Self.base.appendingPathComponent("rest/v1/" + path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query }
        var attempt = 0
        while true {
            var r = URLRequest(url: comps.url!)
            r.httpMethod = method
            r.timeoutInterval = 15
            r.setValue(Self.key, forHTTPHeaderField: "apikey")
            r.setValue("Bearer \(try await validToken())", forHTTPHeaderField: "Authorization")
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let prefer { r.setValue(prefer, forHTTPHeaderField: "Prefer") }
            r.httpBody = body
            let (d, resp) = try await net(r)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 && attempt == 0, var s = session {
                attempt += 1
                s.expires = 0
                session = s // force a refresh and try once more
                continue
            }
            return (d, code)
        }
    }

    /// The whole row, or nil if it doesn't exist yet.
    func getRow(_ area: String) async throws -> [String: JSON]? {
        guard let uid else { throw Failure(message: "Signed out", code: "signed_out") }
        let (d, code) = try await rest("app_state", query: [URLQueryItem(name: "key", value: "eq.\(uid):\(area)"), URLQueryItem(name: "select", value: "data")])
        guard code == 200 else { throw Failure(message: "Couldn’t load (\(code))") }
        guard let rows = JSON.parse(d)?.array, let first = rows.first else { return nil }
        return first["data"]?.object ?? [:]
    }

    /// Merge some keys into a row (the database merges them, so keys other devices
    /// changed are never overwritten). Falls back to read → overlay → write.
    func patchRow(_ area: String, _ patch: [String: JSON]) async throws {
        guard let uid else { throw Failure(message: "Signed out", code: "signed_out") }
        let rowKey = "\(uid):\(area)"
        if patchRPC != false {
            let body = JSON.obj(["p_key": .str(rowKey), "p_patch": .obj(patch)]).data
            let (d, code) = try await rest("rpc/app_state_patch", method: "POST", body: body)
            if code < 300 { patchRPC = true; return }
            let msg = String(data: d, encoding: .utf8) ?? ""
            if code == 404 || msg.contains("PGRST202") || msg.lowercased().contains("could not find the function") { patchRPC = false }
            else { throw Failure(message: "Couldn’t save (\(code))") }
        }
        var cloud = try await getRow(area) ?? [:]
        for (k, v) in patch { cloud[k] = v }
        let iso = ISO8601DateFormatter().string(from: Date())
        let body = JSON.arr([.obj(["key": .str(rowKey), "data": .obj(cloud), "updated_at": .str(iso)])]).data
        let (_, code) = try await rest("app_state", query: [URLQueryItem(name: "on_conflict", value: "key")], method: "POST", body: body, prefer: "resolution=merge-duplicates,return=minimal")
        if code >= 300 { throw Failure(message: "Couldn’t save (\(code))") }
    }

    private func net(_ r: URLRequest) async throws -> (Data, URLResponse) {
        do { return try await URLSession.shared.data(for: r) }
        catch { throw Failure(message: "No connection right now.", code: "network") }
    }
}

/// The sign-in is kept in the iPhone's keychain, in a group Tick, Tape, Tank and their widgets
/// share (Config/App.entitlements; new items go to that group by default).
enum Keychain {
    private static let service = "io.github.rrgehbsb.session"
    private static let old = "io.github.rrgehbsb.tick.session" // Tick before 1.0, only it could read this
    private static func q(_ s: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: s] }

    static func save(_ s: Supa.Session?) {
        guard let s, let d = try? JSONEncoder().encode(s) else {
            SecItemDelete(q(service) as CFDictionary); SecItemDelete(q(old) as CFDictionary)
            return
        }
        // change it in place, so another app never finds it missing for a moment
        if SecItemUpdate(q(service) as CFDictionary, [kSecValueData as String: d] as CFDictionary) == errSecSuccess { return }
        var add = q(service)
        add[kSecValueData as String] = d
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
    static func load() -> Supa.Session? {
        if let s = read(service) { return s }
        guard let s = read(old) else { return nil }
        save(s) // move the old one over, once
        SecItemDelete(q(old) as CFDictionary)
        return s
    }
    /// Really signed out (not just locked, or a hiccup).
    static var isEmpty: Bool {
        SecItemCopyMatching(q(service) as CFDictionary, nil) == errSecItemNotFound && SecItemCopyMatching(q(old) as CFDictionary, nil) == errSecItemNotFound
    }
    private static func read(_ s: String) -> Supa.Session? {
        var r = q(s)
        r[kSecReturnData as String] = true
        r[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(r as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return try? JSONDecoder().decode(Supa.Session.self, from: d)
    }
}
