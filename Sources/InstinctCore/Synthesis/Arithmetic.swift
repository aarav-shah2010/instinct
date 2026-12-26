import Foundation

public struct Amount: Hashable, Sendable {
    public var value: Double
    /// Accepts "1234.5", "$1,234.50", "€ 12", "15%", "(12.00)". Rejects anything with other words in it.
    public static func parse(_ raw: String) -> Amount? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, s.count <= 24 else { return nil }
        var sign = 1.0
        if s.hasPrefix("("), s.hasSuffix(")") { sign = -1; s = String(s.dropFirst().dropLast()) }
        if s.hasPrefix("-") { sign = -sign; s.removeFirst() }
        for c in ["$", "€", "£", "¥", "USD", "EUR", "GBP"] where s.hasPrefix(c) { s = String(s.dropFirst(c.count)); break }
        if s.hasSuffix("%") { s.removeLast() }
        s = s.trimmingCharacters(in: .whitespaces)
        if s.contains(",") {
            let head = s.split(separator: ".", omittingEmptySubsequences: false)[0].split(separator: ",", omittingEmptySubsequences: false)
            guard head.count > 1, (1...3).contains(head[0].count), head.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
            s = s.replacingOccurrences(of: ",", with: "")
        }
        guard !s.isEmpty, s.allSatisfy({ ($0.isASCII && $0.isNumber) || $0 == "." }), let v = Double(s) else { return nil }
        return Amount(value: sign * v)
    }
}

public struct NumberStyle: Codable, Hashable, Sendable {
    public var prefix = "", suffix = ""
    /// nil prints as many decimals as the value needs.
    public var decimals: Int?
    public var grouped = false
    public init(decimals: Int? = nil) { self.decimals = decimals }

    public func render(_ v: Double) -> String {
        guard v.isFinite, abs(v) < 1e15 else { return "" }
        var body: String
        if let decimals {
            let p = pow(10, Double(decimals))
            // Nudge so that 2.675 rounds the way a person expects rather than the way binary does.
            let r = (abs(v) * p + 1e-7).rounded() / p
            body = String(format: "%.\(decimals)f", r)
        } else {
            body = String(format: "%.8f", abs(v))
            while body.hasSuffix("0") { body.removeLast() }
            if body.hasSuffix(".") { body.removeLast() }
        }
        if grouped {
            var parts = body.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            var out = ""
            for (i, c) in parts[0].reversed().enumerated() { if i > 0, i % 3 == 0 { out.append(",") }; out.append(c) }
            parts[0] = String(out.reversed()); body = parts.joined(separator: ".")
        }
        return (v < 0 && Double(body.filter { $0 != "," }) != 0 ? "-" : "") + prefix + body + suffix
    }

    /// Every style that could have produced this text.
    static func infer(_ s: String) -> [NumberStyle] {
        guard Amount.parse(s) != nil, !s.hasPrefix("(") else { return [] }
        var t = s.hasPrefix("-") ? String(s.dropFirst()) : s
        var st = NumberStyle()
        while let c = t.first, !c.isNumber, c != "." { st.prefix.append(c); t.removeFirst() }
        if t.hasSuffix("%") { st.suffix = "%"; t.removeLast() }
        st.grouped = t.contains(",")
        let dec = t.contains(".") ? t.split(separator: ".", omittingEmptySubsequences: false).last!.count : 0
        var fixed = st; fixed.decimals = dec
        return t.hasSuffix("0") && dec > 0 ? [fixed] : [fixed, st]
    }
}

public struct Arithmetic: Codable, Hashable, Sendable {
    public enum Op: String, Codable, Hashable, Sendable, CaseIterable { case add = "+", subtract = "−", multiply = "×", divide = "÷" }
    public enum Operand: Codable, Hashable, Sendable { case field(String), number(Double) }
    public var left: String, op: Op, right: Operand
    /// An optional final multiplier, for "price × quantity × 1.2".
    public var factor: Double?
    public var style: NumberStyle

    func raw(_ r: Record) -> Double? {
        guard let a = r[left].flatMap(Amount.parse)?.value else { return nil }
        let b: Double
        switch right {
        case .field(let f): guard let v = r[f].flatMap(Amount.parse)?.value else { return nil }; b = v
        case .number(let n): b = n
        }
        let v: Double
        switch op {
        case .add: v = a + b
        case .subtract: v = a - b
        case .multiply: v = a * b
        case .divide: guard b != 0 else { return nil }; v = a / b
        }
        return v * (factor ?? 1)
    }

    public func evaluate(_ r: Record) -> String? { raw(r).map(style.render) }

    static func enumerate(_ r: Record, _ output: String) -> [Arithmetic] {
        let styles = NumberStyle.infer(output)
        guard !styles.isEmpty, let target = Amount.parse(output)?.value else { return [] }
        let nums = r.sortedKeys.compactMap { k in Amount.parse(r[k]!).map { (k, $0.value) } }
        var out: [Arithmetic] = []
        func keep(_ a: Arithmetic) { if a.evaluate(r) == output { out.append(a) } }
        func constants(_ exact: Double) -> [Double] {
            var seen: [Double] = []
            for d in 0...4 {
                let p = pow(10, Double(d)), c = (exact * p).rounded() / p
                if c != 0, abs(c) < 1e6, !seen.contains(c) { seen.append(c) }
            }
            return seen
        }
        for st in styles {
            for (i, a) in nums.enumerated() {
                for (j, b) in nums.enumerated() where i != j {
                    for op in Op.allCases where !((op == .add || op == .multiply) && j < i) {
                        let base = Arithmetic(left: a.0, op: op, right: .field(b.0), factor: nil, style: st)
                        keep(base)
                        if op == .multiply, let v = base.raw(r), v != 0 {
                            for c in constants(target / v) where c != 1 { var f = base; f.factor = c; keep(f) }
                        }
                    }
                }
                if a.1 != 0 { for c in constants(target / a.1) where c != 1 {
                    keep(Arithmetic(left: a.0, op: .multiply, right: .number(c), factor: nil, style: st)) } }
                let diff = target - a.1
                for c in constants(abs(diff)).prefix(3) {
                    keep(Arithmetic(left: a.0, op: diff > 0 ? .add : .subtract, right: .number(c), factor: nil, style: st))
                }
            }
        }
        return out
    }
}

public enum Program: Codable, Hashable, Sendable {
    case concat([Atom])
    case arithmetic(Arithmetic)

    public func evaluate(_ e: Evaluator) -> String? {
        switch self {
        case .concat(let atoms):
            var s = ""
            for a in atoms { guard let v = e.value(a) else { return nil }; s += v }
            return s
        case .arithmetic(let a): return a.evaluate(e.record)
        }
    }
    public func evaluate(_ r: Record) -> String? { evaluate(Evaluator(r)) }

    public var fields: Set<String> {
        switch self {
        case .concat(let atoms): Set(atoms.compactMap { if case .field(let f) = $0 { f.field } else { nil } })
        case .arithmetic(let a): if case .field(let f) = a.right { [a.left, f] } else { [a.left] }
        }
    }
}
