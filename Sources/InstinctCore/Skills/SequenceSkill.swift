import Foundation

/// How an interface element is recognised again later. Position is never recorded: it is the first thing to change.
public struct ElementPrint: Codable, Hashable, Sendable {
    public var role: String, label: String, identifier: String
    /// Labels of the containers around it, outermost first.
    public var path: [String]
    /// Which one, among siblings with the same role.
    public var ordinal: Int
    public init(role: String, label: String = "", identifier: String = "", path: [String] = [], ordinal: Int = 0) {
        self.role = role; self.label = label; self.identifier = identifier; self.path = path; self.ordinal = ordinal }
    public var spoken: String {
        let kind = role.replacingOccurrences(of: "AX", with: "").lowercased()
        return label.isEmpty ? "the \(kind.isEmpty ? "element" : kind)" : "“\(label)”"
    }
}

public struct UINode: Hashable, Sendable {
    public var id: Int
    public var print: ElementPrint
    public var isSecure = false, isEnabled = true
    public init(id: Int, print: ElementPrint, isSecure: Bool = false, isEnabled: Bool = true) { self.id = id; self.print = print; self.isSecure = isSecure; self.isEnabled = isEnabled }
}

public enum UIAction: Codable, Hashable, Sendable {
    case press(ElementPrint)
    case enter(ElementPrint, String)
    case key(String)            // "cmd+s"
    case activate(String)       // bundle identifier

    /// Two actions with the same signature are the same step, whatever was typed.
    var signature: String {
        switch self {
        case .press(let e): "press|\(e.role)|\(e.identifier.isEmpty ? e.label : e.identifier)"
        case .enter(let e, _): "enter|\(e.role)|\(e.identifier.isEmpty ? e.label : e.identifier)"
        case .key(let k): "key|\(k)"
        case .activate(let a): "activate|\(a)"
        }
    }
    public var target: ElementPrint? { switch self { case .press(let e), .enter(let e, _): e; default: nil } }
}

public struct UIEvent: Codable, Hashable, Sendable {
    public var app: String, action: UIAction
    public init(app: String, action: UIAction) { self.app = app; self.action = action }
}

public protocol UIDriver: AnyObject {
    func elements(app: String) throws -> [UINode]
    func perform(_ action: UIAction, on node: UINode?, app: String) throws
    /// The text now in an element, for checking that typing worked. nil when it cannot be read.
    func value(of node: UINode, app: String) -> String?
}

/// Finds a remembered element among those on screen, and says how sure it is.
public struct ElementResolver: Codable, Hashable, Sendable {
    public init() {}
    public struct Match: Sendable { public var node: UINode; public var score: Double; public var margin: Double; public var exact: Bool }

    static func similarity(_ a: String, _ b: String) -> Double {
        if a == b { return 1 }
        let x = a.lowercased(), y = b.lowercased()
        if x == y { return 0.98 }
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        func grams(_ s: String) -> Set<String> { let c = Array(" " + s + " "); return Set((0..<c.count - 1).map { String(c[$0...$0 + 1]) }) }
        let g = grams(x), h = grams(y), dice = 2 * Double(g.intersection(h).count) / Double(g.count + h.count)
        let words = Set(Text.words(x)), other = Set(Text.words(y))
        return max(dice, !words.isEmpty && words.isSubset(of: other) ? 0.75 : 0)
    }

    public func score(_ want: ElementPrint, _ have: ElementPrint) -> Double {
        guard want.role == have.role else { return 0 }
        var s = 0.0, w = 0.0
        func add(_ v: Double, _ k: Double) { s += v * k; w += k }
        if !want.identifier.isEmpty { add(want.identifier == have.identifier ? 1 : 0, 3) }
        if !want.label.isEmpty || !have.label.isEmpty { add(Self.similarity(want.label, have.label), 4) }
        if !want.path.isEmpty {
            let shared = want.path.filter(have.path.contains).count
            add(Double(shared) / Double(max(want.path.count, have.path.count, 1)), 1.5)
        }
        add(want.ordinal == have.ordinal ? 1 : 0, want.label.isEmpty && want.identifier.isEmpty ? 3 : 0.5)
        return w > 0 ? s / w : 0
    }

    public func resolve(_ want: ElementPrint, in nodes: [UINode]) -> Match? {
        let ranked = nodes.map { ($0, score(want, $0.print)) }.sorted { $0.1 > $1.1 }
        guard let top = ranked.first, top.1 > 0 else { return nil }
        return Match(node: top.0, score: top.1, margin: top.1 - (ranked.dropFirst().first?.1 ?? 0), exact: top.0.print == want)
    }
}

public struct SequenceSkill: Codable, Hashable, Sendable {
    public enum Slot: Codable, Hashable, Sendable {
        case constant(String)
        /// Asked for at run time.
        case input(String)
        /// Worked out from the inputs.
        case computed(RuleSet)
    }
    public struct Step: Codable, Hashable, Sendable {
        public var app: String, action: UIAction, text: Slot?
        /// Fraction of demonstrations this step appeared in.
        public var support: Double
    }
    public var steps: [Step]
    public var inputs: [String]
    public var demonstrations: [[UIEvent]]
    public var apps: [String] { Array(Set(steps.map(\.app))).sorted() }
    /// Text entry seen only once, so it is unclear whether it changes from run to run.
    public var unsure: [Int]

    public static func learn(_ demos: [[UIEvent]], narration: String = "", decided: [Int: Bool] = [:]) throws -> SequenceSkill {
        let demos = demos.map(tidy)
        guard let first = demos.first, !first.isEmpty else { throw InstinctError.nothingLearned("I did not see any actions in an app.") }
        // Align everything to a growing consensus.
        var columns: [[UIEvent?]] = first.map { [$0] }
        for (d, demo) in demos.enumerated().dropFirst() {
            let a = columns.map { $0.compactMap { $0 }.last!.key }, b = demo.map(\.key)
            var merged: [[UIEvent?]] = []
            for (i, j) in align(a, b) {
                let base = i.map { columns[$0] } ?? Array(repeating: nil, count: d)
                merged.append(base + [j.map { demo[$0] }])
            }
            columns = merged
        }
        let said = Set(Text.words(narration.lowercased()))
        var steps: [Step] = [], inputs: [String] = [], unsure: [Int] = [], values: [(String, [String?])] = []
        for col in columns {
            let seen = col.compactMap { $0 }, e = seen[0]
            var slot: Slot?
            if case .enter(let el, let text) = e.action {
                let texts = col.map { ev -> String? in if case .enter(_, let t)? = ev?.action { t } else { nil } }
                let distinct = Set(texts.compactMap { $0 })
                let label = Text.words((el.label.isEmpty ? el.identifier : el.label).lowercased()).joined(separator: " ")
                let name = unique(label.isEmpty ? "text" : label, inputs)
                let mentioned = !label.isEmpty && Text.words(label).allSatisfy(said.contains)
                let varies = decided[steps.count] ?? (distinct.count > 1 || mentioned)
                if !varies {
                    slot = .constant(text)
                    if demos.count == 1, decided[steps.count] == nil { unsure.append(steps.count) }
                } else if let known = values.first(where: { $0.1 == texts }) { slot = .input(known.0) }
                else if texts.allSatisfy({ $0 != nil }), demos.count > 1, let rule = derive(texts.map { $0! }, from: values) { slot = .computed(rule) }
                else { slot = .input(name); inputs.append(name); values.append((name, texts)) }
            }
            steps.append(Step(app: e.app, action: e.action, text: slot, support: Double(seen.count) / Double(demos.count)))
        }
        return SequenceSkill(steps: steps, inputs: inputs, demonstrations: demos, unsure: unsure)
    }

    /// Is this column always the same function of the ones typed before it?
    private static func derive(_ texts: [String], from values: [(String, [String?])]) -> RuleSet? {
        let known = values.filter { $0.1.allSatisfy { $0 != nil } }
        // Two different values cannot both come from a constant, so agreement here is real evidence.
        guard !known.isEmpty, Set(texts).count > 1 else { return nil }
        let ex = texts.indices.map { i in Example(Record(Dictionary(uniqueKeysWithValues: known.map { ("in." + $0.0, $0.1[i]!) })), texts[i]) }
        let r = Learner(alwaysCost: 0).learn(ex)
        guard r.unexplained.isEmpty, r.rules.count == 1, let p = r.rules[0].programs.first, !p.value.fields.isEmpty else { return nil }
        return r
    }

    private static func unique(_ s: String, _ used: [String]) -> String {
        var n = s, i = 2; while used.contains(n) { n = "\(s) \(i)"; i += 1 }; return n }

    /// Drops noise: repeated activations, and typing that was immediately replaced.
    static func tidy(_ events: [UIEvent]) -> [UIEvent] {
        var out: [UIEvent] = []
        for e in events {
            if case .enter(let el, _) = e.action, case .enter(let prev, _)? = out.last?.action, prev == el { out.removeLast() }
            if case .activate = e.action, out.last == e { continue }
            if case .press(let el) = e.action, case .enter(let f, _)? = out.last?.action, f == el { continue }
            out.append(e)
        }
        // Clicking a field before typing in it is part of typing in it.
        return out.enumerated().filter { i, e in
            guard case .press(let el) = e.action, i + 1 < out.count, case .enter(let f, _) = out[i + 1].action else { return true }
            return el != f
        }.map(\.element)
    }

    /// Global alignment of two action sequences.
    static func align(_ a: [String], _ b: [String]) -> [(Int?, Int?)] {
        var d = [[Int]](repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) { for j in stride(from: b.count - 1, through: 0, by: -1) {
            d[i][j] = a[i] == b[j] ? d[i + 1][j + 1] + 1 : max(d[i + 1][j], d[i][j + 1]) } }
        var out: [(Int?, Int?)] = [], i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, a[i] == b[j] { out.append((i, j)); i += 1; j += 1 }
            else if j >= b.count || (i < a.count && d[i + 1][j] >= d[i][j + 1]) { out.append((i, nil)); i += 1 }
            else { out.append((nil, j)); j += 1 }
        }
        return out
    }

    /// Finds a block of steps done several times in a row in one recording, and returns each pass as its own
    /// demonstration. Filling in three rows by hand is three demonstrations, not one long one.
    public static func repeats(in events: [UIEvent]) -> [[UIEvent]]? {
        let e = tidy(events), k = e.map(\.key)
        guard k.count >= 4 else { return nil }
        for len in 2...(k.count / 2) where k.count % len == 0 {
            let blocks = stride(from: 0, to: k.count, by: len).map { Array(k[$0..<$0 + len]) }
            if Set(blocks).count == 1, Set(blocks[0]).count > 1 { return stride(from: 0, to: e.count, by: len).map { Array(e[$0..<$0 + len]) } }
        }
        return nil
    }

    public func text(for step: Step, _ values: [String: String]) -> (String?, Double) {
        switch step.text {
        case nil: return (nil, 1)
        case .constant(let s): return (s, 1)
        case .input(let n): return (values[n], values[n] == nil ? 0 : 1)
        case .computed(let r):
            let p = r.predict(Record(Dictionary(uniqueKeysWithValues: values.map { ("in." + $0.key, $0.value) })))
            return (p.output, p.confidence)
        }
    }
}

extension UIEvent { var key: String { app + "|" + action.signature } }
