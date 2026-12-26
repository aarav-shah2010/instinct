import Foundation

/// Works out which skill someone means.
///
/// A small neural network (three copies, averaged) reads the phrase. It is trained on this Mac, from scratch, on every
/// phrase ever stored plus a set of everyday requests that belong to no skill. Training from scratch takes a fraction of
/// a second and is the point: a network updated with only the newest phrases forgets the older ones almost completely
/// (see docs/performance.md). Exact phrases are looked up, not guessed.
public struct Router: Codable, Sendable {
    public struct Memory: Codable, Hashable, Sendable { public var text: String, skill: UUID, positive: Bool }
    public private(set) var memories: [Memory] = []
    /// Run without asking only when the network is at least this sure. Otherwise offer choices.
    public var floor = 0.5
    private var nets: [TinyNet] = [], classes: [UUID] = []
    enum CodingKeys: String, CodingKey { case memories, floor }
    public init() {}

    public enum Decision: Hashable, Sendable { case run(UUID, Double), ask([UUID]), none }

    public mutating func remember(_ text: String, _ skill: UUID, positive: Bool = true) {
        let t = Self.clean(text); guard !t.isEmpty else { return }
        memories.removeAll { $0.text == t && ($0.skill == skill || positive) }
        memories.append(Memory(text: t, skill: skill, positive: positive)); nets = []
    }
    public mutating func forget(_ skill: UUID) { memories.removeAll { $0.skill == skill }; nets = [] }

    static func clean(_ s: String) -> String { Text.words(s.lowercased()).joined(separator: " ") }

    static let stop: Set<String> = ["the", "a", "an", "my", "please", "can", "you", "to", "of", "for", "and", "in", "on", "it", "do", "this", "that", "these", "those", "me", "up", "all", "i", "want"]

    /// Words plus character trigrams, so "invoices" and "invoice" are close.
    public static func features(_ s: String) -> [String: Double] {
        var f: [String: Double] = [:]
        for w in s.split(separator: " ").map(String.init) {
            f["w:" + w, default: 0] += stop.contains(w) ? 0.15 : 1
            guard !stop.contains(w) else { continue }
            let c = Array("^" + w + "$")
            for i in 0..<max(0, c.count - 2) { f["g:" + String(c[i...i + 2]), default: 0] += 0.35 }
        }
        return f
    }

    static let width = 512
    public static func vector(_ s: String) -> [Float] {
        var v = [Float](repeating: 0, count: width)
        for (k, x) in features(clean(s)) {
            var h: UInt64 = 1469598103934665603; for b in k.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
            v[Int(h % UInt64(width))] += Float(x) }
        let m = v.reduce(0) { $0 + $1 * $1 }.squareRoot(); return m > 0 ? v.map { $0 / m } : v
    }

    /// Everyday requests that are not about any skill, so the network has something to say "none of these" to.
    static let background = ["what is on my calendar", "how far is the moon", "send a message to anna", "play the next song", "what does this word mean", "call the dentist", "convert ten miles to kilometres", "what is the news today", "turn off the lights", "how many calories in an apple", "directions to the airport", "who is the president of france", "remind me at five", "what year did the titanic sink", "order a pizza", "mute the sound", "spell necessary", "what is the stock price", "tell me something funny", "start a stopwatch", "is the shop open", "how old is the universe", "buy concert tickets", "sing me a song", "what should i cook tonight", "restart the computer", "take a selfie", "good morning", "thank you", "never mind", "help", "hello there"]

    /// Trains the network if anything changed. Cheap enough to do as soon as a skill is approved.
    public mutating func train() {
        guard nets.isEmpty, !memories.isEmpty else { return }
        classes = Array(Set(memories.filter(\.positive).map(\.skill))).sorted { $0.uuidString < $1.uuidString }
        guard !classes.isEmpty else { return }
        let none = classes.count, wanted = Set(memories.filter(\.positive).map(\.text)), rejected = memories.filter { !$0.positive && !wanted.contains($0.text) }
        let good = memories.filter(\.positive)
        let x = (good.map(\.text) + rejected.map(\.text) + Self.background).map(Self.vector)
        let y = good.map { classes.firstIndex(of: $0.skill)! } + Array(repeating: none, count: rejected.count + Self.background.count)
        nets = (1...3).map { seed in var n = TinyNet(inputs: Self.width, hidden: 32, outputs: none + 1, seed: UInt64(seed)); n.train(x, y, epochs: 60, rate: 0.02, seed: UInt64(seed)); return n }
    }

    /// Every skill with its probability, likeliest first. What is missing from the total is "none of these".
    public func scores(_ text: String) -> [(UUID, Double)] {
        let q = Self.clean(text); guard !q.isEmpty else { return [] }
        if let m = memories.first(where: { $0.positive && $0.text == q }) { return [(m.skill, 1)] }
        var me = self; me.train()   // only does work if someone forgot to
        guard !me.nets.isEmpty else { return [] }
        let v = Self.vector(q), p = me.nets.map { $0.predict(v) }
        return me.classes.enumerated().map { i, id in (id, Double(p.reduce(0) { $0 + $1[i] }) / Double(p.count)) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.uuidString < $1.0.uuidString }
    }

    public func route(_ text: String) -> Decision {
        let s = scores(text)
        guard let top = s.first, top.1 >= 0.15 else { return .none }
        if top.1 >= floor { return .run(top.0, top.1) }
        return .ask(s.prefix(3).filter { $0.1 >= 0.08 }.map(\.0))
    }
}
