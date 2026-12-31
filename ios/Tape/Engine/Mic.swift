import AVFoundation
import Foundation

/// Where the sound comes from. `onSound` gets 16 kHz mono, `onTrouble(true)` means a call took
/// the microphone, `onTrouble(false)` that it's ours again.
protocol SoundSource: AnyObject {
    var onSound: (([Float]) -> Void)? { get set }
    var onTrouble: ((Bool) -> Void)? { get set }
    func start() throws
    func stop()
    /// A new lesson starts here (only the test source cares).
    func turn()
}

/// The phone's own microphone. Music and videos keep playing (you can listen with AirPods), only
/// a call takes over, and when it ends the tape goes on by itself.
final class Mic: SoundSource {
    var onSound: (([Float]) -> Void)?
    var onTrouble: ((Bool) -> Void)?
    private var engine = AVAudioEngine()
    private var conv: AVAudioConverter?
    private let out = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(Ear.rate), channels: 1, interleaved: false)!
    private var seen: [NSObjectProtocol] = []
    private var wanted = false

    func start() throws {
        wanted = true
        try open()
        guard seen.isEmpty else { return }
        let c = NotificationCenter.default
        seen.append(c.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, self.wanted, let k = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init) else { return }
            if k == .began { self.onTrouble?(true) } else { self.again() }
        })
        // AirPods in or out, or iOS restarted its sound system
        seen.append(c.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in self?.again() })
        seen.append(c.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in self?.engine = AVAudioEngine(); self?.again() })
    }
    func stop() {
        wanted = false
        seen.forEach { NotificationCenter.default.removeObserver($0) }
        seen = []
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
    func turn() {}

    static func session() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .allowBluetoothA2DP, .defaultToSpeaker])
        try s.setActive(true)
        // the phone's own microphone, also when AirPods are in
        if let b = s.availableInputs?.first(where: { $0.portType == .builtInMic }) { try? s.setPreferredInput(b) }
    }

    private func open() throws {
        try Self.session()
        let node = engine.inputNode
        node.removeTap(onBus: 0)
        engine.stop()
        let f = node.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0 else { throw NSError(domain: "Mic", code: 1) }
        conv = AVAudioConverter(from: f, to: out)
        node.installTap(onBus: 0, bufferSize: 4800, format: f) { [weak self] b, _ in self?.take(b) }
        engine.prepare()
        try engine.start()
    }

    private func again(_ tries: Int = 0) {
        guard wanted else { return }
        do { try open(); onTrouble?(false) }
        catch {
            onTrouble?(true)
            // the call may still be going on: keep trying for ten minutes
            if tries < 200 { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.again(tries + 1) } }
        }
    }

    private func take(_ b: AVAudioPCMBuffer) {
        guard let conv, b.frameLength > 0 else { return }
        let room = AVAudioFrameCount(Double(b.frameLength) * out.sampleRate / b.format.sampleRate) + 32
        guard let o = AVAudioPCMBuffer(pcmFormat: out, frameCapacity: room) else { return }
        var given = false
        conv.convert(to: o, error: nil) { _, st in
            if given { st.pointee = .noDataNow; return nil }
            given = true; st.pointee = .haveData; return b
        }
        guard o.frameLength > 0, let p = o.floatChannelData?[0] else { return }
        onSound?(Array(UnsafeBufferPointer(start: p, count: Int(o.frameLength))))
    }
}

/// Testing without a classroom: plays sound files into the recorder, one per lesson, as fast as
/// the pretend clock runs (-feed <file or folder>, with -fakeNow and -fakeSpeed).
final class Feed: SoundSource {
    var onSound: (([Float]) -> Void)?
    var onTrouble: ((Bool) -> Void)?
    private var files: [URL]
    private let speed: Double
    private let q = DispatchQueue(label: "tape.feed")
    private var timer: DispatchSourceTimer?
    private var file: AVAudioFile?
    private var i = -1

    init?(_ path: String, speed: Double) {
        let u = URL(fileURLWithPath: path)
        let list = (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil))?.filter { ["wav", "m4a"].contains($0.pathExtension) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        files = list ?? [u]
        self.speed = max(1, speed)
        guard !files.isEmpty else { return nil }
    }
    func turn() { q.async { self.i += 1; self.file = try? AVAudioFile(forReading: self.files[self.i % self.files.count]) } }
    func start() throws {
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now(), repeating: 0.1)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }
    func stop() { timer?.cancel(); timer = nil }
    private func tick() {
        guard let f = file else { return }
        let n = AVAudioFrameCount(f.processingFormat.sampleRate * 0.1 * speed)
        guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: n) else { return }
        try? f.read(into: b, frameCount: n)
        if b.frameLength == 0 { f.framePosition = 0; return } // shorter than the lesson: again from the start
        guard let p = b.floatChannelData?[0] else { return }
        // the test files are 16 kHz already
        onSound?(Array(UnsafeBufferPointer(start: p, count: Int(b.frameLength))))
    }
}
