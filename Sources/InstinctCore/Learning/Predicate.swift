import Foundation

/// A test on a record. Rules are guarded by short conjunctions of these.
public enum Predicate: Codable, Hashable, Sendable {
    case equals(String, String)
    case contains(String, String)
    case has(String)
    case missing(String)
    case shape(String, String)
    case atLeast(String, Double)
    case below(String, Double)

    public func holds(_ r: Record) -> Bool {
        switch self {
        case .equals(let f, let v): return r[f]?.caseInsensitiveCompare(v) == .orderedSame
        case .contains(let f, let w): return r[f].map { Text.words($0.lowercased()).contains(w) } ?? false
        case .has(let f): return r[f]?.isEmpty == false
        case .missing(let f): return r[f]?.isEmpty != false
        case .shape(let f, let s): return r[f].map(Self.shape) == s
        case .atLeast(let f, let n): return r[f].flatMap(Amount.parse).map { $0.value >= n } ?? false
        case .below(let f, let n): return r[f].flatMap(Amount.parse).map { $0.value < n } ?? false
        }
    }

    /// "INV_2026-03-14" and "INV_2025-11-02" have the same shape: `a_9-9-9`.
    public static func shape(_ s: String) -> String {
        var out = "", last: Character = "\0"
        for c in s {
            let k: Character = c.isLetter ? "a" : c.isNumber ? "9" : c
            if k != last || (k != "a" && k != "9") { out.append(k) }
            last = k
        }
        return out
    }

    public var field: String {
        switch self {
        case .equals(let f, _), .contains(let f, _), .has(let f), .missing(let f), .shape(let f, _),
             .atLeast(let f, _), .below(let f, _): f
        }
    }

    var cost: Double {
        switch self {
        case .equals("ext", _): 0.4
        case .equals(let f, _) where f.hasPrefix("col."): 1.2
        case .equals: 3.5
        case .contains("name", let w): w.count < 3 ? 2.7 : 1.9
        case .contains(_, let w): w.count < 3 ? 3.2 : 2.6
        case .has: 1.8
        case .missing: 2.2
        case .shape: 2.8
        case .atLeast(_, let n), .below(_, let n): 1.6 + 0.6 * Double(Condition.significantDigits(n) - 1)
        }
    }
}

public struct Condition: Codable, Hashable, Sendable {
    public var all: [Predicate]
    public init(_ all: [Predicate]) { self.all = all }
    public static let always = Condition([])
    public func holds(_ r: Record) -> Bool { all.allSatisfy { $0.holds(r) } }

    static func candidates(_ examples: [Record], against: [Record], universe: [Record]) -> [Predicate] {
        guard let first = examples.first else { return [] }
        var out: [Predicate] = []
        for f in first.sortedKeys {
            let v = first[f]!
            guard !v.isEmpty else { out.append(.missing(f)); continue }
            if v.count <= 40, f != "modified", f != "created", f != "size" { out.append(.equals(f, v)) }
            if f == "name" || f.hasPrefix("col.") { out.append(.shape(f, Predicate.shape(v))) }
            if f.hasPrefix("text.") || f.hasPrefix("col.") { out.append(.has(f)) }
            if f != "size", f != "modified", f != "created" {
                for w in Set(Text.words(v.lowercased())) where Int(w) == nil { out.append(.contains(f, w)) }
            }
        }
        // Numbers: a threshold halfway between the two sides, rounded to something a person would say.
        for f in first.sortedKeys {
            let mine = examples.compactMap { $0[f].flatMap(Amount.parse)?.value }
            let theirs = against.compactMap { $0[f].flatMap(Amount.parse)?.value }
            guard mine.count == examples.count, let lo = mine.min(), let hi = mine.max(), !theirs.isEmpty else { continue }
            if let t = theirs.max(), t < lo { out += steps(above: t, upTo: lo).map { .atLeast(f, $0) } }
            if let t = theirs.min(), t > hi { out += steps(above: hi, upTo: t).map { .below(f, $0) } }
        }
        for f in Set(against.flatMap(\.fields.keys)).subtracting(first.fields.keys).sorted() { out.append(.missing(f)) }
        return out.filter { p in examples.allSatisfy(p.holds) }
    }

    /// Plausible cut-offs in (low, high], roundest first. Keeping several is what lets a question narrow them down.
    static func steps(above low: Double, upTo high: Double) -> [Double] {
        var out = [round(between: low, high)], step = pow(10, log10(max(abs(high), abs(low), 1)).rounded(.up))
        while step > 1e-3, out.count < 14 {
            for s in [step, step / 2] {
                let first = (low / s).rounded(.down) * s + s, n = Int(min(20, max(0, (high - first) / s + 1)))
                if n > 12 { return out }
                for i in 0..<n { let c = first + Double(i) * s; if c <= high, !out.contains(c) { out.append(c) } }
            }
            step /= 10
        }
        return out
    }
    static func significantDigits(_ d: Double) -> Int { let s = NumberStyle().render(d).filter(\.isNumber); return max(1, String(s.reversed().drop { $0 == "0" }.reversed()).count) }

    /// The roundest number in (low, high].
    static func round(between low: Double, _ high: Double) -> Double {
        var step = pow(10, (log10(max(abs(high), abs(low), 1))).rounded(.up))
        while step > 1e-4 {
            for s in [step, step / 2] { let c = (high / s).rounded(.down) * s; if c > low { return c } }
            step /= 10
        }
        return high
    }

    /// Guards that accept every example in the group and reject everything else, as a posterior.
    static func learn(_ examples: [Record], rejecting: [Record], universe: [Record], alwaysCost: Double,
                      hints: CostModel = CostModel()) -> [Weighted<Condition>] {
        let preds = candidates(examples, against: rejecting, universe: universe)
        // Many cut-offs on one column are one idea, so they share one idea's worth of prior.
        var family: [String: Double] = [:]
        for p in preds { switch p { case .atLeast(let f, _), .below(let f, _): family[f, default: 0] += 1; default: break } }
        func price(_ p: Predicate) -> Double {
            var c = max(0.1, p.cost + hints.guardHint(p))
            switch p { case .atLeast(let f, _), .below(let f, _): c += Foundation.log(family[f] ?? 1); default: break }
            // When everything is in scope by default, a restriction needs a reason.
            if alwaysCost < 1, rejecting.isEmpty { c += 2 }
            // A test that singles out exactly what was shown is probably describing an accident.
            if universe.count > examples.count {
                let hits = universe.reduce(0) { $0 + (p.holds($1) ? 1 : 0) }
                if hits <= examples.count { c += 2.5 } else if universe.count >= 4, hits <= examples.count * 2 { c += 0.8 }
            }
            return c
        }
        let priced = preds.map { ($0, price($0)) }.sorted { $0.1 < $1.1 }.prefix(48)
        var found: [(Condition, Double)] = []
        func clean(_ c: Condition) -> Bool { !rejecting.contains(where: c.holds) }
        if rejecting.isEmpty { found.append((.always, max(0, alwaysCost + (hints.hints["guard.always"] ?? 0) + (hints.personal["guard.always"] ?? 0)))) }
        for (p, c) in priced where clean(Condition([p])) { found.append((Condition([p]), c)) }
        for (i, a) in priced.enumerated() {
            for b in priced.dropFirst(i + 1) where a.0.field != b.0.field {
                let c = Condition([a.0, b.0])
                if clean(c) { found.append((c, a.1 + b.1 + 0.5)) }
            }
        }
        if found.isEmpty {
            // Greedy conjunction: keep adding whichever test rejects the most of what is left.
            var chosen: [Predicate] = [], left = rejecting, cost = 0.0
            while !left.isEmpty, chosen.count < 5 {
                guard let next = priced.max(by: { a, b in
                    left.filter { !a.0.holds($0) }.count < left.filter { !b.0.holds($0) }.count }),
                      left.contains(where: { !next.0.holds($0) }) else { return [] }
                chosen.append(next.0); cost += next.1; left = left.filter(next.0.holds)
            }
            if left.isEmpty { found.append((Condition(chosen), cost)) }
        }
        return Array(Weighted.posterior(found.sorted { $0.1 < $1.1 }.prefix(24).map { $0 }))
    }
}
