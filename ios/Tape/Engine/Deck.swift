import AVFoundation
import MediaPlayer
import Observation

/// The player. It joins the parts softly, keeps the voice natural at any speed, goes on with the
/// screen off, and answers to the lock screen and AirPods.
@MainActor @Observable
final class Deck {
    private(set) var reel: Reel?
    private(set) var playing = false { didSet { if playing != oldValue { onTurn?() } } }
    var speed: Double = { let v = UserDefaults.standard.double(forKey: "tape.speed"); return v >= 0.5 ? v : 1 }() {
        didSet { UserDefaults.standard.set(speed, forKey: "tape.speed"); rebase(); pitch.rate = Float(speed); tell(); onTurn?() }
    }
    /// Changes when another lesson starts.
    private(set) var id: String?

    /// Where the sound of a lesson is.
    @ObservationIgnored var file: (String) -> URL? = { _ in nil }
    @ObservationIgnored var name: (String) -> (title: String, line: String) = { _ in ("Lesson", "") }
    /// A lesson was heard to its end.
    @ObservationIgnored var onHeard: ((String) -> Void)?
    /// Started or stopped (the widget shows it).
    @ObservationIgnored var onTurn: (() -> Void)?
    /// Runs without sound (sample data).
    @ObservationIgnored var silent = false

    @ObservationIgnored private var base = 0.0
    @ObservationIgnored private var since = Date()
    @ObservationIgnored private var tick: Task<Void, Never>?
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private let pitch = AVAudioUnitTimePitch()
    @ObservationIgnored private let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(Ear.rate), channels: 1, interleaved: false)!
    @ObservationIgnored private var wired = false
    @ObservationIgnored private var startedAt = 0.0 // the reel second the player's clock began at
    @ObservationIgnored private var feeder: Feeder?
    @ObservationIgnored private var resume = false

    init() {
        let c = NotificationCenter.default
        c.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let k = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let o = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated {
                guard let self else { return }
                if k == .began { self.resume = self.playing; self.pause() } else if k == .ended, self.resume, o.contains(.shouldResume) { self.play() }
            }
        }
        // AirPods out: stop, don't blast it into the room
        c.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            let r = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            MainActor.assumeIsolated { if r == .oldDeviceUnavailable { self?.pause() } }
        }
        c.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { guard let self, self.playing else { return }; let u = self.now; self.halt(); self.base = u; self.run() }
        }
        remote()
    }

    // MARK: where it is

    /// The second of the reel that's playing (smooth, for drawing).
    var now: Double {
        guard let r = reel else { return 0 }
        return min(r.length, max(0, playing ? base + Date().timeIntervalSince(since) * speed : base))
    }
    var left: Double { ((reel?.length ?? 0) - now) / speed }
    func isOn(_ key: String) -> Bool { reel?.key == key }
    private func rebase() { let n = now; base = n; since = Date() }

    // MARK: buttons

    /// Puts a reel on (it stays where it was if it's the same one).
    func load(_ r: Reel, at u: Double? = nil) {
        let was = playing
        if reel?.key != r.key || reel != r { halt(); playing = false; reel = r; base = u ?? Self.saved(r.key, r.length) }
        else if let u { base = u }
        since = Date()
        id = r.spot(base)?.id
        if was, playing == false, u != nil { play() }
    }
    func play() {
        guard let r = reel, r.length > 0, !playing else { return }
        if base >= r.length - 0.5 { base = 0 }
        run()
    }
    func pause() {
        guard playing else { return }
        base = now
        playing = false
        halt()
        keep(); tell()
    }
    func toggle() { playing ? pause() : play() }
    func seek(_ u: Double) {
        guard let r = reel else { return }
        let was = playing
        if was { halt(); playing = false }
        base = min(max(0, u), max(0, r.length - 0.1)); since = Date()
        id = r.spot(base)?.id
        if was { run() } else { keep(); tell() }
        onTurn?()
    }
    func skip(_ s: Double) { seek(now + s) }
    func jump(_ way: Int) {
        guard let r = reel else { return }
        let i = r.stop(at: now)
        if way < 0, now - r.stops[i].at > 4 { return seek(r.stops[i].at) }
        let n = i + way
        guard r.stops.indices.contains(n) else { if way > 0 { pause() } else { seek(0) }; return }
        seek(r.stops[n].at)
    }
    func close() { pause(); reel = nil; id = nil; MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }

    // MARK: running

    private func run() {
        guard let r = reel else { return }
        since = Date(); playing = true
        id = r.spot(base)?.id
        if !silent { sound(r) }
        tell()
        tick?.cancel()
        tick = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                self?.beat()
            }
        }
    }
    private func halt() {
        tick?.cancel(); tick = nil
        feeder?.stop(); feeder = nil
        if wired { player.stop() }
    }
    private func beat() {
        guard playing, let r = reel else { return }
        if !silent, let t = player.lastRenderTime, let p = player.playerTime(forNodeTime: t) {
            let real = startedAt + Double(p.sampleTime) / p.sampleRate
            if abs(real - now) > 0.12 { base = real; since = Date() } // the sound is right, the drawing follows
        }
        let u = now, n = r.spot(u)?.id
        if n != id {
            if let old = id { onHeard?(old) }
            id = n
            tell(); onTurn?()
        }
        if u >= r.length - 0.05 {
            if let n { onHeard?(n) }
            base = r.length; playing = false
            halt()
            keep(done: true); tell()
        }
    }

    private func sound(_ r: Reel) {
        if !Rec.shared.running {
            let s = AVAudioSession.sharedInstance()
            try? s.setCategory(.playback, mode: .spokenAudio)
            try? s.setActive(true)
        }
        if !wired {
            engine.attach(player); engine.attach(pitch)
            engine.connect(player, to: pitch, format: fmt)
            engine.connect(pitch, to: engine.mainMixerNode, format: fmt)
            wired = true
        }
        pitch.rate = Float(speed)
        if !engine.isRunning { try? engine.start() }
        guard engine.isRunning else { return }
        startedAt = base
        let f = Feeder(r, from: base, player: player, fmt: fmt, file: Dictionary(uniqueKeysWithValues: Set(r.pieces.map(\.id)).compactMap { i in file(i).map { (i, $0) } }))
        feeder = f
        f.fill { [weak self] in Task { @MainActor in guard let self, self.playing, self.feeder === f else { return }; self.player.play(); self.base = self.startedAt; self.since = Date() } }
    }

    // MARK: it remembers where you stopped

    private func keep(done: Bool = false) {
        guard let r = reel else { return }
        var m = UserDefaults.standard.dictionary(forKey: "tape.places") as? [String: Double] ?? [:]
        m[r.key] = done ? nil : base
        if m.count > 60 { m = m.filter { _ in Bool.random() }; m[r.key] = base }
        UserDefaults.standard.set(m, forKey: "tape.places")
    }
    static func saved(_ key: String, _ length: Double) -> Double {
        let u = (UserDefaults.standard.dictionary(forKey: "tape.places") as? [String: Double])?[key] ?? 0
        return u < length - 3 ? u : 0
    }

    // MARK: lock screen and AirPods

    private func remote() {
        let c = MPRemoteCommandCenter.shared()
        func on(_ k: MPRemoteCommand, _ f: @escaping @MainActor (Deck, MPRemoteCommandEvent) -> Void) {
            k.isEnabled = true
            k.addTarget { [weak self] e in
                guard let self else { return .commandFailed }
                MainActor.assumeIsolated { f(self, e) }
                return .success
            }
        }
        on(c.playCommand) { d, _ in d.play() }
        on(c.pauseCommand) { d, _ in d.pause() }
        on(c.togglePlayPauseCommand) { d, _ in d.toggle() }
        c.skipBackwardCommand.preferredIntervals = [15]
        c.skipForwardCommand.preferredIntervals = [15]
        on(c.skipBackwardCommand) { d, _ in d.skip(-15) }
        on(c.skipForwardCommand) { d, _ in d.skip(15) }
        on(c.changePlaybackPositionCommand) { d, e in if let e = e as? MPChangePlaybackPositionCommandEvent { d.seek(e.positionTime) } }
    }
    private func tell() {
        guard let r = reel, !silent, let id else { return }
        let n = name(id)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: n.title, MPMediaItemPropertyArtist: n.line, MPMediaItemPropertyAlbumTitle: r.title,
            MPMediaItemPropertyPlaybackDuration: r.length, MPNowPlayingInfoPropertyElapsedPlaybackTime: now,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? speed : 0, MPNowPlayingInfoPropertyDefaultPlaybackRate: speed
        ]
        MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
    }
}

/// Reads the parts ahead of the player, a few seconds at a time, with soft joins.
private final class Feeder: @unchecked Sendable {
    private let reel: Reel, player: AVAudioPlayerNode, fmt: AVAudioFormat, urls: [String: URL]
    private var files: [String: AVAudioFile] = [:]
    private let q = DispatchQueue(label: "tape.feeder", qos: .userInitiated)
    private var u: Double
    private var stopped = false
    private let lock = NSLock()
    init(_ r: Reel, from: Double, player: AVAudioPlayerNode, fmt: AVAudioFormat, file: [String: URL]) { reel = r; u = from; self.player = player; self.fmt = fmt; urls = file }
    private var over: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    func stop() { lock.lock(); stopped = true; lock.unlock() }
    func fill(_ ready: @escaping () -> Void) {
        q.async {
            for _ in 0..<3 { self.next() }
            ready()
        }
    }
    private func next() {
        guard !over, u < reel.length - 0.01, let s = reel.spot(u + 0.0005) else { return }
        let p = reel.pieces[s.i], t = p.a + max(0, u - p.at), len = min(8, p.b - t)
        let n = AVAudioFrameCount(max(1, len * fmt.sampleRate))
        guard let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n) else { return }
        b.frameLength = n
        let x = b.floatChannelData![0]
        for i in 0..<Int(n) { x[i] = 0 }
        if let f = open(p.id) {
            f.framePosition = min(max(0, AVAudioFramePosition(t * fmt.sampleRate)), f.length)
            if let r = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: n), (try? f.read(into: r, frameCount: n)) != nil, let y = r.floatChannelData?[0] {
                for i in 0..<Int(min(n, r.frameLength)) { x[i] = y[i] }
            }
        }
        let edge = min(320, Int(n) / 2) // 20 ms
        if t <= p.a + 0.01 { for i in 0..<edge { x[i] *= Float(i) / Float(edge) } }
        if t + len >= p.b - 0.01 { for i in 0..<edge { x[Int(n) - 1 - i] *= Float(i) / Float(edge) } }
        u += Double(n) / fmt.sampleRate
        if t + len >= p.b - 0.01 { u = max(u, p.at + p.b - p.a) } // rounding never adds up
        guard !over else { return }
        player.scheduleBuffer(b, completionCallbackType: .dataConsumed) { [weak self] _ in self?.q.async { self?.next() } }
    }
    private func open(_ id: String) -> AVAudioFile? {
        if let f = files[id] { return f }
        guard let u = urls[id], let f = try? AVAudioFile(forReading: u) else { return nil }
        files[id] = f
        return f
    }
}
