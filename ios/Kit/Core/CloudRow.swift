import Foundation
import Observation

/// One synced row (uid:<area>), the same rules as the website's Row():
///  • push = only the keys changed on this phone, merged into the cloud row
///    (stamped _pushAt), never the whole row
///  • pull = overlay the cloud onto this copy, never wipe; skip when _pushAt is
///    unchanged (compared with ==, both values from the cloud)
///  • no pulls while an edit is waiting to go up
///  • edits not yet sent survive the app closing (kept on the phone, sent next time)
@MainActor @Observable
final class CloudRow {
    let area: String
    private(set) var data: [String: JSON] = [:]
    /// bumps on every change, so views refresh
    private(set) var rev = 0
    private(set) var ready = false

    @ObservationIgnored private let owner: String?
    @ObservationIgnored private weak var supa: Supa?
    @ObservationIgnored private var dirty: Set<String> = []
    @ObservationIgnored private var gen: [String: Int] = [:]
    @ObservationIgnored private var lastRemoteAt: Double? = nil
    @ObservationIgnored private var pushTask: Task<Void, Never>? = nil
    @ObservationIgnored private var pushing = false
    @ObservationIgnored private var synced = false
    @ObservationIgnored private var initial: Set<String> = []
    @ObservationIgnored private var lastLocalEdit = Date.distantPast
    @ObservationIgnored var merge: [String: (JSON?, JSON?) -> JSON] = [:]
    @ObservationIgnored var onChange: (() -> Void)?

    init(area: String, supa: Supa?, demo: [String: JSON]? = nil) {
        self.area = area
        self.supa = supa
        self.owner = supa?.uid
        if let demo {
            data = demo
            ready = true
            return
        }
        if let c = Self.read(file(".json")), let o = c.object { data = o }
        if let d = Self.read(file(".dirty.json"))?.array { dirty = Set(d.compactMap { $0.string }) }
        initial = Set(data.keys)
    }

    var isDemo: Bool { supa == nil }

    func get(_ k: String) -> JSON? { data[k] }

    func set(_ k: String, _ v: JSON) {
        data[k] = v
        gen[k, default: 0] += 1
        dirty.insert(k)
        lastLocalEdit = Date()
        rev += 1
        save()
        onChange?()
        schedulePush(0.5)
    }

    var pending: Bool { pushTask != nil || pushing || !dirty.isEmpty }

    private func schedulePush(_ delay: Double) {
        guard !isDemo else { dirty.removeAll(); return }
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1e9))
            guard !Task.isCancelled else { return }
            await self?.push()
        }
    }

    func flush() async {
        guard !dirty.isEmpty else { return }
        pushTask?.cancel()
        pushTask = nil
        await push()
    }

    private func push() async {
        pushTask = nil
        guard let supa, !isDemo, supa.uid == owner, !dirty.isEmpty, !pushing else { return }
        pushing = true
        let keys = Array(dirty)
        var snap: [String: Int] = [:]
        for k in keys { snap[k] = gen[k] ?? 0 }
        var failed = false
        do {
            let cloud = try await supa.getRow(area) ?? [:]
            var patch: [String: JSON] = [:]
            for k in keys {
                let local = data[k] ?? .null
                if let m = merge[k] { patch[k] = m(cloud[k], local) }
                else if !synced, !initial.contains(k), let c = cloud[k] { patch[k] = Self.addOnly(c, local) }
                else { patch[k] = local }
            }
            let at = (Date().timeIntervalSince1970 * 1000).rounded()
            patch["_pushAt"] = .num(at)
            try await supa.patchRow(area, patch)
            var changed = false
            for k in keys where (gen[k] ?? 0) == snap[k] {
                dirty.remove(k)
                if patch[k] != data[k] { data[k] = patch[k]; changed = true }
            }
            synced = true
            ready = true
            lastRemoteAt = at
            for (k, v) in cloud where k != "_pushAt" && k != "_localAt" && !dirty.contains(k) && !keys.contains(k) {
                let nv = merge[k].map { $0(data[k], v) } ?? v
                if nv != data[k] { data[k] = nv; changed = true }
            }
            save()
            if changed { rev += 1; onChange?() }
        } catch {
            failed = true
        }
        pushing = false
        if !dirty.isEmpty { schedulePush(failed ? 5 : 0.5) }
    }

    /// Overlay the cloud copy (skipped while an edit is waiting, or right after one).
    func pull(force: Bool = false) async {
        guard let supa, !isDemo, supa.uid == owner, !pending else { return }
        if !force, Date().timeIntervalSince(lastLocalEdit) < 4 { return }
        do {
            let row = try await supa.getRow(area)
            let first = !ready
            ready = true
            guard let row else { synced = true; if first { rev += 1; onChange?() }; return }
            let at = row["_pushAt"]?.double ?? 0
            if !force && !first && at == lastRemoteAt { return }
            if pending { return }
            lastRemoteAt = at
            var changed = first
            for (k, v) in row where k != "_pushAt" && k != "_localAt" {
                let nv = merge[k].map { $0(data[k], v) } ?? v
                if nv != data[k] { data[k] = nv; changed = true }
            }
            synced = true
            save()
            if changed { rev += 1; onChange?() }
        } catch {}
    }

    /// Before this phone's first sync its edits may only add to what's in the cloud.
    static func addOnly(_ cloud: JSON, _ local: JSON) -> JSON {
        switch (cloud, local) {
        case (.arr(let c), .arr(let l)):
            let seen = Set(c.map { String(data: $0.data, encoding: .utf8) ?? "" })
            return .arr(c + l.filter { !seen.contains(String(data: $0.data, encoding: .utf8) ?? "") })
        case (.obj(let c), .obj(let l)):
            var out = c
            for (k, v) in l { out[k] = c[k].map { addOnly($0, v) } ?? v }
            return .obj(out)
        default:
            return local
        }
    }

    // MARK: on-phone copy

    private func file(_ suffix: String) -> URL? {
        guard let owner else { return nil }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("rows/\(owner)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(area + suffix)
    }
    private func save() {
        guard !isDemo else { return }
        if let f = file(".json") { try? JSON.obj(data).data.write(to: f, options: .atomic) }
        if let f = file(".dirty.json") { try? JSON.arr(dirty.map { .str($0) }).data.write(to: f, options: .atomic) }
    }
    private static func read(_ url: URL?) -> JSON? {
        guard let url, let d = try? Data(contentsOf: url) else { return nil }
        return JSON.parse(d)
    }
}
