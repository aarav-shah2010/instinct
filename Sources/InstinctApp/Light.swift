import SwiftUI
import MetalKit

/// The picture at the heart of INSTINCT: every strand is a program that still fits what you showed.
/// Examples are knots that all strands must pass through. Doubt spreads the strands into their own colours;
/// when only one reading is left they pull together into a single red cord.
struct Light: Equatable {
    /// 0 is certain, 1 is wide open.
    var doubt: Double = 0.6
    var pins: Int = 1
    var energy: Double = 0.25
    var seed: Double = 1
    var height: Double = 0.30
    /// Where the middle of the picture sits, as a share of its height.
    var centre: Double = 0.5
    static func forSkill(_ id: UUID, doubt: Double, pins: Int) -> Light { Light(doubt: doubt, pins: pins, energy: 0.2, seed: Double(abs(id.uuidString.hashValueStable % 997)) / 40) }
}
extension String { var hashValueStable: Int { utf8.reduce(5381) { ($0 &* 33 &+ Int($1)) & 0xFFFFFFF } } }

final class LightRenderer: NSObject, MTKViewDelegate {
    struct Uniforms { var size: SIMD2<Float>, time: Float, doubt: Float, energy: Float, seed: Float, height: Float, scale: Float, pins: Float, strands: Float, width: Float, gain: Float, centre: Float }
    static let strands = 160, segments = 260
    /// Set while taking pictures of a window that may be behind others.
    static var always = false
    let device: MTLDevice, queue: MTLCommandQueue, strand: MTLRenderPipelineState, dot: MTLRenderPipelineState
    var target = Light(), now = Light(doubt: 1, pins: 0, energy: 1), shownPins: Float = 0, clock: Float = 0, last = CACurrentMediaTime(), still = false

    // Compiled when the app starts, so building needs only the Command Line Tools.
    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float2 size; float time, doubt, energy, seed, height, scale, pins, strands, width, gain, centre; };
    struct V { float4 pos [[position]]; float3 color; float side; float glow; };
    // Dyed thread. Doubt keeps the dyes apart; certainty is one colour.
    static float3 dyed(float s, float doubt) {
        float3 d[5] = { float3(0.77, 0.125, 0.227), float3(0.90, 0.60, 0.07), float3(0.14, 0.28, 0.56), float3(0.10, 0.52, 0.44), float3(0.50, 0.30, 0.17) };
        // Threads that agree lie side by side, so each colour reads as one ribbon instead of mixing to brown.
        int i = s < 0.34 ? 0 : s < 0.52 ? 1 : s < 0.73 ? 2 : s < 0.89 ? 3 : 4; return mix(d[0], d[i], smoothstep(0.04, 0.32, doubt)); }
    static float pinAt(int i, float n) { return (float(i) + 0.62) / (n + 0.24); }
    static float2 path(float t, float s, constant U& u) {
        float a = u.seed * 6.2831, k = u.time;
        float y = 0.55 * sin(t * 5.1 + a + k * 0.16) + 0.30 * sin(t * 9.7 - a * 1.7 - k * 0.11) + 0.15 * sin(t * 17.3 + a * 0.6 + k * 0.23);
        float open = 1.0;
        for (int i = 0; i < 8; i++) { float w = clamp(u.pins - float(i), 0.0, 1.0); if (w <= 0.0) break; float d = (t - pinAt(i, max(u.pins, 1.0))) / 0.105; open *= 1.0 - w * exp(-d * d); }
        float c = s * 2.0 - 1.0;
        float wander = 0.62 * sin(t * 7.0 + c * 3.4 + a + k * 0.31) + 0.38 * sin(t * 13.0 - c * 5.1 + k * 0.19);
        float spread = u.doubt * open * (c * 0.75 + wander * 0.5) * (0.9 + 0.35 * u.energy);
        return float2(t * 1.16 - 0.08, u.centre + u.height * (y * 0.62 + spread)); }
    vertex V strand(uint vid [[vertex_id]], uint iid [[instance_id]], constant U& u [[buffer(0)]]) {
        const float n = \(segments).0; float t = float(vid / 2) / n, side = (vid & 1) ? 1.0 : -1.0, s = (float(iid) + 0.5) / u.strands;
        float2 p = path(t, s, u) * u.size, q = path(t + 1.0 / n, s, u) * u.size, d = normalize(q - p), nrm = float2(-d.y, d.x);
        p += nrm * side * u.width * u.scale; p += u.gain * float2(5.0, 9.0) * u.scale;
        float turn = t * 60.0 + s * 40.0;
        V o; o.pos = float4(p.x / u.size.x * 2 - 1, 1 - p.y / u.size.y * 2, 0, 1); o.side = side;
        o.color = dyed(s, u.doubt) * (0.80 + 0.30 * (0.5 + 0.5 * sin(turn))) * (0.88 + 0.24 * fract(s * 57.31)); o.glow = u.gain > 0.0 ? 2.0 : 0.0; return o; }
    vertex V pin(uint vid [[vertex_id]], uint iid [[instance_id]], constant U& u [[buffer(0)]]) {
        float2 c[4] = { float2(-1,-1), float2(1,-1), float2(-1,1), float2(1,1) }; float w = clamp(u.pins - float(iid), 0.0, 1.0), t = pinAt(int(iid), max(u.pins, 1.0));
        float2 p = path(t, 0.5, u) * u.size + c[vid] * 24.0 * u.scale * (0.4 + 0.6 * w);
        V o; o.pos = float4(p.x / u.size.x * 2 - 1, 1 - p.y / u.size.y * 2, 0, 1); o.color = float3(c[vid], w); o.side = 0; o.glow = 1; return o; }
    fragment float4 shade(V in [[stage_in]]) {
        if (in.glow > 1.5) { float a = (1.0 - in.side * in.side) * 0.045; return float4(float3(0.06, 0.13, 0.11) * a, a); }
        if (in.glow > 0.5) { float2 q = in.color.xy * float2(1.0, 1.5); float r = length(q), a = (1.0 - smoothstep(0.42, 0.47, r)) * in.color.z; return float4(float3(0.77, 0.125, 0.227) * a, a); }
        float x = fabs(in.side), a = 1.0 - smoothstep(0.55, 1.0, x); float3 c = in.color + 0.13 * smoothstep(0.55, 0.0, fabs(in.side + 0.28)); return float4(min(c, 1.0) * a, a); }
    """

    static let shared: LightRenderer? = LightRenderer()
    override convenience init() { self.init(MTLCreateSystemDefaultDevice()!)! }
    init?(_ d: MTLDevice?) {
        guard let d, let q = d.makeCommandQueue(), let lib = try? d.makeLibrary(source: Self.source, options: nil) else { return nil }
        device = d; queue = q
        func pipe(_ v: String) -> MTLRenderPipelineState? {
            let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: v); p.fragmentFunction = lib.makeFunction(name: "shade"); let c = p.colorAttachments[0]!
            c.pixelFormat = .bgra8Unorm; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? d.makeRenderPipelineState(descriptor: p) }
        guard let a = pipe("strand"), let b = pipe("pin") else { return nil }; strand = a; dot = b; super.init() }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        // Nothing is drawn for a window nobody can see, and a background window gets half the frames.
        guard Self.always || view.window?.occlusionState.contains(.visible) == true else { last = CACurrentMediaTime(); return }
        let fps = NSApp.isActive || now.energy > 0.5 ? 60 : 30; if view.preferredFramesPerSecond != fps { view.preferredFramesPerSecond = fps }
        let t = CACurrentMediaTime(), dt = Float(min(0.05, t - last)); last = t; step(dt)
        guard let p = view.currentRenderPassDescriptor, let d = view.currentDrawable, let b = queue.makeCommandBuffer() else { return }
        encode(p, b, view.drawableSize, Float(view.window?.backingScaleFactor ?? 2)); b.present(d); b.commit() }
    func step(_ dt: Float) {
        // Critically damped approach: quick to react, never bouncy.
        let k = Double(1 - exp(-dt * 3.2)); now.doubt += (target.doubt - now.doubt) * k; now.energy += (target.energy - now.energy) * Double(1 - exp(-dt * 6)); now.height += (target.height - now.height) * k; now.centre += (target.centre - now.centre) * k; now.seed += (target.seed - now.seed) * Double(1 - exp(-dt * 2))
        shownPins += (Float(target.pins) - shownPins) * Float(k); if abs(Float(target.pins) - shownPins) < 0.004 { shownPins = Float(target.pins) }
        if !still { clock += dt * (0.7 + 1.6 * Float(now.energy)) } }
    func encode(_ p: MTLRenderPassDescriptor, _ b: MTLCommandBuffer, _ size: CGSize, _ scale: Float) {
        guard size.width > 1, let e = b.makeRenderCommandEncoder(descriptor: p) else { return }
        var u = Uniforms(size: SIMD2(Float(size.width), Float(size.height)), time: clock, doubt: Float(now.doubt), energy: Float(now.energy), seed: Float(now.seed), height: Float(now.height), scale: scale, pins: min(8, shownPins), strands: Float(Self.strands), width: 0, gain: 0, centre: Float(now.centre))
        e.setRenderPipelineState(strand)
        for (n, w, g) in [(12, Float(6), Float(1)), (Self.strands, 1.15, 0)] { u.strands = Float(n); u.width = w; u.gain = g; e.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Self.segments * 2 + 2, instanceCount: n) }
        if shownPins > 0.01 { e.setRenderPipelineState(dot); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: min(8, Int(shownPins.rounded(.up)))) }
        e.endEncoding() }
}

struct LightView: NSViewRepresentable {
    var light: Light
    @Environment(\.accessibilityReduceMotion) private var reduce
    final class Passthrough: MTKView { override func hitTest(_ p: NSPoint) -> NSView? { nil } }
    func makeCoordinator() -> LightRenderer? { LightRenderer(MTLCreateSystemDefaultDevice()) }
    func makeNSView(context: Context) -> MTKView {
        let v = Passthrough(frame: .zero, device: context.coordinator?.device); v.delegate = context.coordinator; v.colorPixelFormat = .bgra8Unorm; v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        v.layer?.isOpaque = false; v.preferredFramesPerSecond = 60; v.setAccessibilityElement(false); return v }
    func updateNSView(_ v: MTKView, context: Context) { context.coordinator?.target = light; context.coordinator?.still = reduce }
}

/// A skill's own mark, drawn small. Same rules as the big one: pins, strands, colour for doubt.
struct Mark: View {
    var light: Light
    var body: some View {
        Canvas { g, z in
            let colors: [Color] = light.doubt < 0.14 ? [Ink.madder] : [Ink.umber, Ink.cyan, Ink.mint, Ink.marigold, Ink.madder]
            let n = max(1, min(4, light.pins)), pins = (0..<n).map { (Double($0) + 0.62) / (Double(n) + 0.24) }, a = light.seed * 6.28
            func y(_ t: Double, _ c: Double) -> Double { let open = pins.reduce(1.0) { $0 * (1 - exp(-pow((t - $1) / 0.14, 2))) }
                return 0.5 + 0.30 * (0.62 * sin(t * 5.1 + a) + 0.38 * sin(t * 9.7 - a * 1.7)) + 0.42 * light.doubt * open * c }
            for (i, c) in colors.enumerated() { var p = Path(); for k in 0...40 { let t = Double(k) / 40, q = CGPoint(x: t * z.width, y: y(t, colors.count == 1 ? 0 : Double(i) / 2 - 1) * z.height); k == 0 ? p.move(to: q) : p.addLine(to: q) }
                g.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: colors.count == 1 ? 3 : 1.4, lineCap: .round)) }
            for t in pins { let q = CGPoint(x: t * z.width, y: y(t, 0) * z.height); g.fill(Path(ellipseIn: CGRect(x: q.x - 1.8, y: q.y - 1.8, width: 3.6, height: 3.6)), with: .color(Color(red: 0.55, green: 0.07, blue: 0.15))) }
        }.accessibilityHidden(true)
    }
}
