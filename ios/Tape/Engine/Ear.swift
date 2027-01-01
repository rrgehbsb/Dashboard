import Foundation
import SherpaOnnxC

/// Turns Hebrew speech into text on the phone itself. Free, works offline, nothing is sent
/// anywhere. Model: zipformer2-66m-streaming-he by Yakov Kolani (CC BY 4.0), run by sherpa-onnx.
/// Use it from one queue at a time.
final class Ear {
    static let rate = 16000
    private let rec: OpaquePointer
    private var stream: OpaquePointer
    private var total = 0       // samples heard
    private var offset = 0.0    // where the sentence being said started, in seconds

    init?() {
        func file(_ n: String, _ x: String) -> String? { Bundle.main.path(forResource: n, ofType: x) ?? Bundle.main.path(forResource: n, ofType: x, inDirectory: "Model") }
        guard let e = file("encoder.int8", "onnx"), let d = file("decoder.int8", "onnx"), let j = file("joiner.int8", "onnx"), let k = file("tokens", "txt") else { return nil }
        var held: [UnsafeMutablePointer<CChar>] = []
        func c(_ s: String) -> UnsafePointer<CChar>? { guard let p = strdup(s) else { return nil }; held.append(p); return UnsafePointer(p) }
        defer { held.forEach { free($0) } }
        var g = SherpaOnnxOnlineRecognizerConfig()
        g.feat_config.sample_rate = Int32(Self.rate)
        g.feat_config.feature_dim = 80
        g.model_config.transducer.encoder = c(e)
        g.model_config.transducer.decoder = c(d)
        g.model_config.transducer.joiner = c(j)
        g.model_config.tokens = c(k)
        g.model_config.num_threads = 2
        g.model_config.provider = c("cpu")
        g.model_config.model_type = c("zipformer2")
        g.decoding_method = c("greedy_search")
        g.enable_endpoint = 1
        g.rule1_min_trailing_silence = 2.4
        g.rule2_min_trailing_silence = 1.0
        g.rule3_min_utterance_length = 20
        guard let r = SherpaOnnxCreateOnlineRecognizer(&g) else { return nil }
        guard let s = SherpaOnnxCreateOnlineStream(r) else { SherpaOnnxDestroyOnlineRecognizer(r); return nil }
        rec = r; stream = s
    }
    deinit { SherpaOnnxDestroyOnlineStream(stream); SherpaOnnxDestroyOnlineRecognizer(rec) }

    /// Start a new lesson.
    func reset() {
        SherpaOnnxDestroyOnlineStream(stream)
        stream = SherpaOnnxCreateOnlineStream(rec)
        total = 0; offset = 0
    }

    /// Give it sound (already levelled, 16 kHz). Returns the sentences that are finished.
    func hear(_ x: [Float]) -> [Line] { heard(x).flatMap(Self.lines) }

    /// The same, as single words with their times, one list for each stretch of talking.
    func heard(_ x: [Float]) -> [[Word]] {
        var done: [[Word]] = []
        var i = 0
        while i < x.count {
            let n = min(5120, x.count - i)
            x.withUnsafeBufferPointer { p in SherpaOnnxOnlineStreamAcceptWaveform(stream, Int32(Self.rate), p.baseAddress! + i, Int32(n)) }
            i += n; total += n
            while SherpaOnnxIsOnlineStreamReady(rec, stream) != 0 { SherpaOnnxDecodeOnlineStream(rec, stream) }
            if SherpaOnnxOnlineStreamIsEndpoint(rec, stream) != 0 {
                done.append(saying())
                SherpaOnnxOnlineStreamReset(rec, stream)
                offset = Double(total) / Double(Self.rate)
            }
        }
        return done
    }

    /// What's being said right now (it can still change).
    func now() -> [Line] { Self.lines(saying()) }
    private func saying() -> [Word] {
        guard let r = SherpaOnnxGetOnlineStreamResult(rec, stream) else { return [] }
        defer { SherpaOnnxDestroyOnlineRecognizerResult(r) }
        let n = Int(r.pointee.count)
        guard n > 0, let arr = r.pointee.tokens_arr, let ts = r.pointee.timestamps else { return [] }
        var tok: [(String, Double)] = []
        for i in 0..<n { if let p = arr[i] { tok.append((String(cString: p).replacingOccurrences(of: "\u{2581}", with: " "), offset + Double(ts[i]))) } }
        return Self.words(tok, end: Double(total) / Double(Self.rate))
    }

    /// The lesson is over: the last words.
    func finish() -> [Line] { finished().flatMap(Self.lines) }
    func finished() -> [[Word]] {
        let quiet = [Float](repeating: 0, count: Self.rate * 3 / 2)
        var out = heard(quiet)
        SherpaOnnxOnlineStreamInputFinished(stream)
        while SherpaOnnxIsOnlineStreamReady(rec, stream) != 0 { SherpaOnnxDecodeOnlineStream(rec, stream) }
        out.append(saying())
        return out
    }

    struct Word: Codable { var w: String, t: Double, e: Double }

    /// Word pieces to words.
    private static func words(_ tok: [(String, Double)], end: Double) -> [Word] {
        var words: [Word] = []
        for (i, x) in tok.enumerated() {
            let next = i + 1 < tok.count ? tok[i + 1].1 : end, e = min(max(next, x.1 + 0.08), x.1 + 0.55)
            if x.0.hasPrefix(" ") || words.isEmpty { words.append(Word(w: x.0.trimmingCharacters(in: .whitespaces), t: x.1, e: e)) }
            else { words[words.count - 1].w += x.0; words[words.count - 1].e = e }
        }
        words.removeAll { $0.w.isEmpty }
        return words
    }

    /// Words to sentences: a new line at a full stop, a real pause, or when it gets long.
    static func lines(_ words: [Word]) -> [Line] {
        var out: [Line] = [], cur: [Word] = []
        func close() {
            guard let a = cur.first, let b = cur.last else { return }
            out.append(Line(t: (a.t * 100).rounded() / 100, e: (b.e * 100).rounded() / 100, s: cur.map(\.w).joined(separator: " ")))
            cur = []
        }
        for (i, w) in words.enumerated() {
            cur.append(w)
            let gap = i + 1 < words.count ? words[i + 1].t - w.e : 0
            let stop = w.w.last.map { ".?!".contains($0) } ?? false, comma = w.w.last == ","
            if (stop && cur.count >= 3) || gap > 1.1 || (comma && cur.count >= 11) || cur.count >= 20 { close() }
        }
        close()
        return out
    }
}

/// A teacher at the board is quiet and far away. This turns the volume up slowly, the way a
/// good microphone would, for the listener and for the tape you play later.
struct Gain {
    private var g: Float = 1
    private var level: Float? = nil
    private let target: Float = 0.08, most: Float = 40

    mutating func apply(_ x: inout [Float]) {
        guard !x.isEmpty else { return }
        var i = 0
        while i < x.count {
            let n = min(8000, x.count - i)
            var sum: Float = 0
            for k in i..<(i + n) { sum += x[k] * x[k] }
            let r = (sum / Float(n)).squareRoot() + 1e-6
            let part = Float(n) / 8000
            if let l = level { level = r > l ? l + (r - l) * 0.3 * part : l + (r - l) * 0.05 * part } else { level = r }
            let to = min(most, target / max(level!, 1e-4)), step = (to - g) / Float(n)
            for k in 0..<n { x[i + k] = max(-0.98, min(0.98, x[i + k] * (g + step * Float(k)))) }
            g = to
            i += n
        }
    }
}
