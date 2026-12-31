import Foundation

/// The small shared folder the three apps and their widgets can all read (an App Group).
/// Each app writes its own file; widgets only read. Never put a sign-in here.
enum Box {
    static let group = "group.io.github.rrgehbsb"
    nonisolated(unsafe) static let defaults = UserDefaults(suiteName: group) ?? .standard
    static let dir: URL = {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("box", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    /// Dark or white: one choice for all three apps.
    static var light: Bool {
        get { let d = UserDefaults.standard; return d.object(forKey: "tick.light") != nil ? d.bool(forKey: "tick.light") : defaults.bool(forKey: "light") }
        set { defaults.set(newValue, forKey: "light"); UserDefaults.standard.removeObject(forKey: "tick.light") }
    }

    static func write<T: Encodable>(_ v: T, _ name: String) {
        guard let d = try? JSONEncoder().encode(v) else { return }
        try? d.write(to: dir.appendingPathComponent(name + ".json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent(name + ".json")) else { return nil }
        return try? JSONDecoder().decode(type, from: d)
    }
    static func remove(_ name: String) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(name + ".json")) }
}
