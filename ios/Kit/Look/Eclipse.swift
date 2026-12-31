import MetalKit
import SwiftUI

/// The one picture all three apps share: a dark moon sliding over the sun. The light still
/// showing is what's left (minutes until you go, rest before the next set, lesson still to hear).
/// At zero the whole ring lights up.
struct Eclipse: View {
    var light: Double                 // 1 = plenty left, 0 = fully covered
    var pulse = 0                     // change it and the ring flares once (you ticked something)
    var center: CGPoint
    var radius: CGFloat
    @Environment(\.pal) private var pal
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var seen = true

    var body: some View {
        let v = EclipseLayer(light: Float(light), pulse: pulse, center: center, radius: radius, run: seen && phase == .active, still: still)
            .onAppear { seen = true }.onDisappear { seen = false }
            .accessibilityHidden(true).allowsHitTesting(false)
        if pal == .dark { v } else { v.colorInvert() }
    }
}

private struct EclipseLayer: UIViewRepresentable {
    let light: Float, pulse: Int, center: CGPoint, radius: CGFloat, run: Bool, still: Bool
    func makeCoordinator() -> EclipsePainter { EclipsePainter() }
    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: EclipsePainter.device)
        v.delegate = context.coordinator
        v.colorPixelFormat = .bgra8Unorm
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        v.backgroundColor = .black
        // soft light needs neither full sharpness nor 60 pictures a second: easy on the battery
        v.contentScaleFactor = 2; v.autoResizeDrawable = true
        v.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 15 : 30
        context.coordinator.k = min(1.3, light + 0.5)
        return v
    }
    func updateUIView(_ v: MTKView, context: Context) {
        let c = context.coordinator
        c.target = light; c.center = center; c.radius = radius; c.still = still
        if pulse != c.lastPulse { c.lastPulse = pulse; c.flare = 1 }
        v.isPaused = !run
    }
}

private final class EclipsePainter: NSObject, MTKViewDelegate {
    struct U { var size: SIMD2<Float>, center: SIMD2<Float>; var radius: Float, t: Float, k: Float, flare: Float }
    static let device = MTLCreateSystemDefaultDevice()
    static let queue = device?.makeCommandQueue()
    static let pipe: MTLRenderPipelineState? = {
        guard let d = device, let l = try? d.makeLibrary(source: source, options: nil) else { return nil }
        let p = MTLRenderPipelineDescriptor()
        p.vertexFunction = l.makeFunction(name: "eclipseV"); p.fragmentFunction = l.makeFunction(name: "eclipseF")
        p.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try? d.makeRenderPipelineState(descriptor: p)
    }()
    var target: Float = 0, k: Float = 1, flare: Float = 0, lastPulse = 0, center = CGPoint.zero, radius: CGFloat = 100, still = false
    private var t: Float = 40, last = CACurrentMediaTime()

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in v: MTKView) {
        guard v.bounds.width > 0, let s = Self.pipe, let r = v.currentRenderPassDescriptor, let d = v.currentDrawable,
              let b = Self.queue?.makeCommandBuffer(), let e = b.makeRenderCommandEncoder(descriptor: r) else { return }
        let now = CACurrentMediaTime(), dt = Float(min(0.1, now - last)); last = now
        if !still { t += dt }
        k += (target - k) * (1 - exp(-dt * 4)); flare *= exp(-dt * 2.6)
        var u = U(size: .init(Float(v.bounds.width), Float(v.bounds.height)), center: .init(Float(center.x), Float(center.y)), radius: Float(radius), t: t, k: max(0, k), flare: flare)
        e.setRenderPipelineState(s)
        e.setFragmentBytes(&u, length: MemoryLayout<U>.stride, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding(); b.present(d); b.commit()
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct V { float4 p [[position]]; float2 uv; };
    struct U { float2 size; float2 center; float radius; float t; float k; float flare; };
    vertex V eclipseV(uint i [[vertex_id]]) { float2 q = float2((i << 1) & 2, i & 2); V o; o.p = float4(q * 2 - 1, 0, 1); o.uv = float2(q.x, 1 - q.y); return o; }
    static float h21(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
    static float noise(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * f * (f * (f * 6 - 15) + 10); return mix(mix(h21(i), h21(i + float2(1, 0)), f.x), mix(h21(i + float2(0, 1)), h21(i + float2(1, 1)), f.x), f.y); }
    static float fbm(float2 p, int n) { float s = 0, a = .5; for (int i = 0; i < n; i++) { s += a * noise(p); p = float2x2(.8, -.6, .6, .8) * p * 2.02 + 17.1; a *= .5; } return s; }
    fragment float4 eclipseF(V v [[stage_in]], constant U &u [[buffer(0)]]) {
      float2 p = v.uv * u.size; float2 dir = normalize(float2(.72, -.62)); float2 q = (p - u.center) / u.radius; float d = length(q);
      float tot = 1 - smoothstep(0., .20, u.k);
      float side = mix(.5 + .5 * dot(dir, q / max(d, .001)), .92, tot);
      float sun = length(q - dir * u.k * .16);
      float px = 1.2 / u.radius;
      float disc = smoothstep(1. + px, 1. - px, sun), moon = smoothstep(1. - px, 1. + px, d), cor = 0;
      if (d > .98) {
        float r = d - 1; float2 n = q / d;
        float st = fbm(n * 2.7 + 9. + r * float2(.35, -.30) + u.t * .012, 5) * .62 + fbm(n * 9.5 + 31. - r * float2(.5, .4) - u.t * .02, 4) * .38;
        cor = exp(-r * 2.1) * .34 * (.35 + 1.25 * st) + exp(-r * 9.) * .5 + pow(max(st, 0.), 3.) * exp(-r * 1.15) * .55;
        cor *= mix(.16, 1.15, pow(side, 1.7)) * (1 + .55 * tot + 1.5 * u.flare);
      }
      float rim = exp(-abs(d - 1.004) * 95.) * mix(.10, 1.1, pow(side, 2.4)) * (1 + .5 * tot + 1.2 * u.flare);
      float2 dq = q - dir; float fl = length(dq);
      float dia = (exp(-fl * 15.) * 1.7 + exp(-fl * 4.2) * .42) * (1 - smoothstep(.035, 0., u.k)) * (1 + 1.6 * u.flare);
      float body = (1 - moon) * (.012 + .018 * fbm(q * 3.2 + 4., 4) * smoothstep(1., .2, d));
      float l = moon * (cor + disc * 1.6) + rim + dia * mix(.35, 1., moon) + body;
      float3 c = float3(l); c = mix(c, c * float3(1.0, .93, .84), saturate(dia * .7));
      c = 1 - exp(-c * 1.25);
      c *= smoothstep(u.size.y, u.size.y * .80, p.y);
      c += (h21(v.p.xy + fract(u.t) * 61.) - .5) * .016;
      return float4(c, 1);
    }
    """
}
