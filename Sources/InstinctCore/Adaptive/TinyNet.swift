import Foundation

/// Deterministic random numbers, so every experiment can be repeated exactly.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    var s: UInt64
    public init(_ seed: UInt64) { s = seed &+ 0x9E3779B97F4A7C15 }
    public mutating func next() -> UInt64 {
        s = s &+ 0x9E3779B97F4A7C15; var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
}

/// A small feed-forward network trained with Adam, by back-propagation, on this Mac.
/// With `hidden == 0` it is multinomial logistic regression.
public struct TinyNet: Codable, Sendable {
    public let inputs: Int, hidden: Int, outputs: Int
    var w1: [Float], b1: [Float], w2: [Float], b2: [Float]

    public init(inputs: Int, hidden: Int, outputs: Int, seed: UInt64 = 7) {
        self.inputs = inputs; self.hidden = hidden; self.outputs = outputs
        var r = SeededRandom(seed)
        func he(_ n: Int, _ fan: Int) -> [Float] { let k = (2 / Float(max(fan, 1))).squareRoot(); return (0..<n).map { _ in Float.random(in: -1...1, using: &r) * k } }
        w1 = hidden > 0 ? he(inputs * hidden, inputs) : []; b1 = Array(repeating: 0, count: hidden)
        w2 = hidden > 0 ? he(hidden * outputs, hidden) : Array(repeating: 0, count: inputs * outputs); b2 = Array(repeating: 0, count: outputs)
    }

    public var parameters: Int { w1.count + b1.count + w2.count + b2.count }

    private func forward(_ x: [Float]) -> (h: [Float], p: [Float]) {
        var h = x
        if hidden > 0 {
            h = b1
            for i in 0..<inputs where x[i] != 0 { let v = x[i]; for k in 0..<hidden { h[k] += v * w1[i * hidden + k] } }
            for k in 0..<hidden { h[k] = max(0, h[k]) }
        }
        var z = b2
        for i in h.indices where h[i] != 0 { let v = h[i]; for o in 0..<outputs { z[o] += v * w2[i * outputs + o] } }
        let m = z.max() ?? 0; let e = z.map { exp($0 - m) }, s = e.reduce(0, +)
        return (h, e.map { $0 / s })
    }
    public func predict(_ x: [Float]) -> [Float] { forward(x).p }

    /// Returns the final mean loss.
    @discardableResult
    public mutating func train(_ x: [[Float]], _ y: [Int], epochs: Int, rate: Float = 0.01, decay: Float = 1e-4, seed: UInt64 = 1) -> Float {
        var r = SeededRandom(seed), order = Array(x.indices), t: Float = 0, loss: Float = 0
        var m = [[Float]](), v = [[Float]]()
        for n in [w1.count, b1.count, w2.count, b2.count] { m.append(Array(repeating: 0, count: n)); v.append(Array(repeating: 0, count: n)) }
        func step(_ p: inout [Float], _ g: [Float], _ k: Int, _ m: inout [[Float]], _ v: inout [[Float]], _ t: Float) {
            let c1 = 1 - pow(0.9, t), c2 = 1 - pow(0.999, t)
            for i in p.indices {
                let gi = g[i] + decay * p[i]
                m[k][i] = 0.9 * m[k][i] + 0.1 * gi; v[k][i] = 0.999 * v[k][i] + 0.001 * gi * gi
                p[i] -= rate * (m[k][i] / c1) / ((v[k][i] / c2).squareRoot() + 1e-7)
            }
        }
        for _ in 0..<epochs {
            order.shuffle(using: &r); loss = 0
            for batch in stride(from: 0, to: order.count, by: 16) {
                let ids = order[batch..<min(batch + 16, order.count)], n = Float(ids.count)
                var g1 = [Float](repeating: 0, count: w1.count), gb1 = [Float](repeating: 0, count: b1.count)
                var g2 = [Float](repeating: 0, count: w2.count), gb2 = [Float](repeating: 0, count: b2.count)
                for id in ids {
                    let (h, p) = forward(x[id])
                    loss -= log(max(p[y[id]], 1e-9))
                    let d = p.enumerated().map { ($1 - ($0 == y[id] ? 1 : 0)) / n }
                    for o in 0..<outputs { gb2[o] += d[o] }
                    for i in h.indices where h[i] != 0 { for o in 0..<outputs { g2[i * outputs + o] += h[i] * d[o] } }
                    if hidden > 0 {
                        var back = [Float](repeating: 0, count: hidden)
                        for k in 0..<hidden where h[k] > 0 { for o in 0..<outputs { back[k] += d[o] * w2[k * outputs + o] }; gb1[k] += back[k] }
                        for i in 0..<inputs where x[id][i] != 0 { for k in 0..<hidden { g1[i * hidden + k] += x[id][i] * back[k] } }
                    }
                }
                t += 1
                step(&w2, g2, 2, &m, &v, t); step(&b2, gb2, 3, &m, &v, t)
                if hidden > 0 { step(&w1, g1, 0, &m, &v, t); step(&b1, gb1, 1, &m, &v, t) }
            }
        }
        return loss / Float(max(1, x.count))
    }
}
