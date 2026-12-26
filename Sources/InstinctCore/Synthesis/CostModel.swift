import Foundation

/// A log-linear prior over programs. Cost is in nats: a program one nat cheaper is e times likelier.
///
/// The defaults encode what people usually mean. `personal` holds what *this* person usually means,
/// and is the only part that changes with use (see `PersonalPrior`).
public struct CostModel: Codable, Hashable, Sendable {
    public var personal: [String: Double] = [:]
    /// Temporary nudges from what the user said while teaching. Never persisted into `personal`.
    public var hints: [String: Double] = [:]
    public init() {}

    static let defaults: [String: Double] = [
        "const": 1.0, "const.word": 1.7, "const.letter": 0.10, "const.digit": 1.2, "const.mark": 0.12,
        "field": 0.9, "broken.letters": 2.4, "broken.digits": 0.7,
        "x.token": 0.7, "x.piece": 0.8, "x.section": 0.3, "x.rest": 1.4, "x.date": 0.1, "x.digits": 1.9,
        "x.index": 0.35, "x.fromEnd": 0.35, "x.alnum": 0.2,
        "order.plain": 0, "order.monthFirst": 0.4, "order.dayFirst": 0.4,
        "t.lower": 0.6, "t.upper": 0.6, "t.title": 0.6, "t.hyphenate": 0.7, "t.underscore": 0.7,
        "t.kebab": 0.7, "t.snake": 0.7, "t.squash": 0.9, "t.spaced": 0.8, "t.initial": 1.9, "t.initials": 1.5,
        "t.amount": 0.6, "t.wholeAmount": 1.0, "t.pad": 0.8, "t.date": 0.3, "t.date.rare": 0.9,
        "from.name": 0.1, "from.ext": 0, "from.modified": 0.7, "from.created": 1.3, "from.text": 0.3,
        "from.folder": 1.0, "from.size": 2.0, "from.title": 0.9, "from.col": 0,
        "math": 1.6, "math.number": 2.0, "math.factor": 2.2, "math.numberDigit": 0.9, "math.natural": 0.4,
        "math.divide": 0.3, "math.subtract": 0.2,
    ]

    func weight(_ f: String) -> Double { (Self.defaults[f] ?? 0) + (personal[f] ?? 0) + (hints[f] ?? 0) }

    func cost(_ features: [(String, Double)]) -> Double {
        max(0.02, features.reduce(0) { $0 + weight($1.0) * $1.1 })
    }

    static func origin(_ field: String) -> String {
        if field.hasPrefix("col.") { return "from.col" }
        if field == "text.title" { return "from.title" }
        if field.hasPrefix("text.") { return "from.text" }
        return "from." + field
    }

    static func features(_ a: Atom) -> [(String, Double)] {
        switch a {
        case .const(let s):
            var digits = 0, letters = 0, marks = 0
            for c in s { if c.isLetter { letters += 1 } else if c.isNumber { digits += 1 } else { marks += 1 } }
            return [("const", 1), ("const.word", Double(Text.runs(s, .letters).count)), ("const.letter", Double(letters)),
                    ("const.digit", Double(digits)), ("const.mark", Double(marks))]
        case .field(let f):
            var out: [(String, Double)] = [("field", 1), (origin(f.field), 1), ("is." + f.field, 1)]
            func index(_ i: Int) {
                out.append(("x.index", Double(i >= 0 ? i : -i - 1)))
                if i < 0 { out.append(("x.fromEnd", 1)) }
            }
            switch f.extract {
            case .whole: break
            case .token(let c, let i): out.append(("x.token", 1)); index(i); if c == .alnum { out.append(("x.alnum", 1)) }
            case .piece(let d, let i): out.append((d.count > 1 ? "x.section" : "x.piece", 1)); index(i)
            case .after, .beforeLast: out.append(("x.rest", 1))
            case .date(let i, let o): out.append(("x.date", 1)); out.append(("order." + o.rawValue, 1)); index(i)
            case .digits: out.append(("x.digits", 1))
            }
            switch f.transform {
            case .identity: break
            case .pad: out.append(("t.pad", 1))
            case .date(let d):
                let common: Set<DateFormat> = [.isoDay, .isoMonth, .year, .month2, .day2, .monthName, .monthShort]
                out.append((common.contains(d) ? "t.date" : "t.date.rare", 1)); out.append(("fmt." + d.rawValue, 1))
            default: out.append(("t.\(f.transform)", 1))
            }
            return out
        }
    }

    static func features(_ p: Program) -> [(String, Double)] {
        switch p {
        case .concat(let atoms): return atoms.flatMap { features($0) }
        case .arithmetic(let a):
            var out: [(String, Double)] = [("math", 1)]
            func digits(_ n: Double) -> Double {
                Double(NumberStyle(decimals: nil).render(n).filter(\.isNumber).drop(while: { $0 == "0" }).count) }
            if case .number(let n) = a.right { out += [("math.number", 1), ("math.numberDigit", digits(n))] }
            if let f = a.factor { out += [("math.factor", 1), ("math.numberDigit", digits(f))] }
            if a.style.decimals == nil { out.append(("math.natural", 1)) }
            if a.op == .divide { out.append(("math.divide", 1)) }
            if a.op == .subtract { out.append(("math.subtract", 1)) }
            return out
        }
    }

    func cost(_ a: Atom) -> Double { cost(Self.features(a)) }
    public func cost(_ p: Program) -> Double {
        switch p {
        case .concat(let atoms): atoms.reduce(0) { $0 + cost($1) }
        case .arithmetic: cost(Self.features(p))
        }
    }
}

public struct Weighted<T: Codable & Hashable & Sendable>: Codable, Hashable, Sendable {
    public var value: T
    /// Posterior probability within its group. Sums to one.
    public var weight: Double
    public init(_ value: T, _ weight: Double) { self.value = value; self.weight = weight }

    /// Turns costs into a normalised posterior.
    static func posterior(_ items: [(T, Double)]) -> [Weighted<T>] {
        guard let best = items.map(\.1).min() else { return [] }
        let w = items.map { exp(best - $0.1) }, z = w.reduce(0, +)
        return zip(items, w).map { Weighted($0.0.0, $0.1 / z) }.sorted { $0.weight > $1.weight }
    }
}
