import Foundation

// The vocabulary of the transformation language. A program is a sequence of atoms;
// an atom is either literal text or a piece of a field, optionally reshaped.

public enum TokenClass: String, Codable, Hashable, Sendable, CaseIterable { case digits, letters, alnum }

public enum Extract: Codable, Hashable, Sendable {
    case whole
    /// The nth run of a character class. Negative counts from the end.
    case token(TokenClass, Int)
    /// The nth piece when split on a delimiter. Negative counts from the end.
    case piece(String, Int)
    /// Everything after the first / before the last delimiter.
    case after(String)
    case beforeLast(String)
    /// The nth date, read in a given order.
    case date(Int, DateOrder)
    /// A slice of just the digits: phone numbers, codes.
    case digits(Int, Int)
}

public enum Transform: Codable, Hashable, Sendable {
    case identity, lower, upper, title
    case hyphenate, underscore, kebab, snake, squash, spaced
    case initial, initials
    case amount          // "$1,234.50" -> "1234.50"
    case wholeAmount     // "$1,234.50" -> "1234"
    case pad(Int)
    case date(DateFormat)
}

public struct FieldAtom: Codable, Hashable, Sendable {
    public var field: String, extract: Extract, transform: Transform
    public init(_ field: String, _ extract: Extract = .whole, _ transform: Transform = .identity) {
        self.field = field; self.extract = extract; self.transform = transform
    }
}

public enum Atom: Codable, Hashable, Sendable {
    case const(String)
    case field(FieldAtom)
}

enum Text {
    static let delimiters = [" - ", ", ", " ", "_", "-", ",", ".", "/", "@", ":", "|", "#", ";", "("]

    static func runs(_ s: String, _ c: TokenClass) -> [String] {
        func ok(_ ch: Character) -> Bool {
            switch c {
            case .digits: ch.isASCII && ch.isNumber
            case .letters: ch.isLetter
            case .alnum: ch.isLetter || ch.isNumber
            }
        }
        var out: [String] = [], cur = ""
        for ch in s {
            if ok(ch) { cur.append(ch) } else if !cur.isEmpty { out.append(cur); cur = "" }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    static func pieces(_ s: String, _ d: String) -> [String] {
        s.components(separatedBy: d).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static func pick<T>(_ a: [T], _ i: Int) -> T? {
        let k = i >= 0 ? i : a.count + i
        return a.indices.contains(k) ? a[k] : nil
    }

    static func words(_ s: String) -> [String] { runs(s, .alnum) }

    static func title(_ s: String) -> String {
        var out = "", start = true
        for ch in s {
            if ch.isLetter || ch.isNumber {
                out += start ? ch.uppercased() : ch.lowercased(); start = false
            } else { out.append(ch); start = ch != "'" && ch != "’" }
        }
        return out
    }
}

extension Extract {
    /// The extracted text, or for dates the day itself.
    enum Value { case text(String), day(Day) }

    func apply(_ s: String) -> Value? {
        switch self {
        case .whole: return s.isEmpty ? nil : .text(s)
        case .token(let c, let i): return Text.pick(Text.runs(s, c), i).map(Value.text)
        case .piece(let d, let i):
            guard s.contains(d), let p = Text.pick(Text.pieces(s, d), i), !p.isEmpty else { return nil }
            return .text(p)
        case .after(let d):
            guard let r = s.range(of: d) else { return nil }
            let t = s[r.upperBound...].trimmingCharacters(in: .whitespaces)
            return t.isEmpty ? nil : .text(t)
        case .beforeLast(let d):
            guard let r = s.range(of: d, options: .backwards) else { return nil }
            let t = s[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
            return t.isEmpty ? nil : .text(t)
        case .date(let i, let o): return Text.pick(DateScanner.scan(s, order: o), i).map(Value.day)
        case .digits(let start, let len):
            let d = Array(s.filter { $0.isASCII && $0.isNumber })
            guard start + len <= d.count else { return nil }
            return .text(String(d[start..<start + len]))
        }
    }
}

extension Transform {
    static let textual: [Transform] = [.identity, .lower, .upper, .title, .hyphenate, .underscore, .kebab,
                                       .snake, .squash, .spaced, .initial, .initials, .amount, .wholeAmount,
                                       .pad(2), .pad(3), .pad(4)]

    func apply(_ v: Extract.Value) -> String? {
        switch (self, v) {
        case (.date(let f), .day(let d)): return f.render(d)
        case (.date, _), (_, .day): return nil
        case (.identity, .text(let s)): return s
        case (.lower, .text(let s)): return s.lowercased()
        case (.upper, .text(let s)): return s.uppercased()
        case (.title, .text(let s)): return Text.title(s)
        case (.hyphenate, .text(let s)): return Text.words(s).joined(separator: "-")
        case (.underscore, .text(let s)): return Text.words(s).joined(separator: "_")
        case (.kebab, .text(let s)): return Text.words(s).joined(separator: "-").lowercased()
        case (.snake, .text(let s)): return Text.words(s).joined(separator: "_").lowercased()
        case (.squash, .text(let s)): return Text.words(s).joined()
        case (.spaced, .text(let s)):   // only when it does something `whole` does not
            let w = Text.words(s).joined(separator: " "); return w == s ? nil : w
        case (.initial, .text(let s)): return s.first.flatMap { $0.isLetter ? String($0).uppercased() : nil }
        case (.initials, .text(let s)):
            let w = Text.runs(s, .letters); return w.count > 1 ? w.map { $0.prefix(1).uppercased() }.joined() : nil
        case (.amount, .text(let s)): return Amount.parse(s).map { _ in s.filter { $0.isNumber || $0 == "." || $0 == "-" } }
        case (.wholeAmount, .text(let s)): return Amount.parse(s).map { String(Int($0.value.magnitude < 1e15 ? $0.value : 0)) }
        case (.pad(let n), .text(let s)):
            guard !s.isEmpty, s.count < n, s.allSatisfy({ $0.isASCII && $0.isNumber }) else {
                return s.count == n && s.allSatisfy({ $0.isASCII && $0.isNumber }) ? s : nil
            }
            return String(repeating: "0", count: n - s.count) + s
        }
    }
}

/// Evaluates atoms against one record, remembering every answer.
public final class Evaluator {
    let record: Record
    private var memo: [FieldAtom: String?] = [:]
    public init(_ record: Record) { self.record = record }

    public func value(_ a: FieldAtom) -> String? {
        if let hit = memo[a] { return hit }
        let v = record[a.field].flatMap { a.extract.apply($0) }.flatMap { a.transform.apply($0) }
        memo[a] = .some(v)
        return v
    }

    public func value(_ a: Atom) -> String? {
        switch a { case .const(let s): s; case .field(let f): value(f) }
    }
}

enum AtomEnumerator {
    /// All extractions that say something about this particular value.
    static func extracts(_ s: String) -> [Extract] {
        guard !s.isEmpty, s.count <= 400 else { return [] }
        var out: [Extract] = [.whole]
        for c in TokenClass.allCases {
            let n = Text.runs(s, c).count
            guard n > 0 else { continue }
            if n == 1, Text.runs(s, c)[0] == s { continue }
            for i in 0..<min(n, 8) { out.append(.token(c, i)) }
            for i in 1...min(n, 4) { out.append(.token(c, -i)) }
        }
        for d in Text.delimiters where s.contains(d) {
            let n = Text.pieces(s, d).count
            for i in 0..<min(n, 6) { out.append(.piece(d, i)) }
            for i in 1...min(n, 3) { out.append(.piece(d, -i)) }
            if n > 2 { out.append(.after(d)); out.append(.beforeLast(d)) }
        }
        for o in DateOrder.allCases {
            let n = DateScanner.scan(s, order: o).count
            for i in 0..<min(n, 3) { out.append(.date(i, o)) }
            if n > 1 { out.append(.date(-1, o)) }
        }
        let digits = s.filter { $0.isASCII && $0.isNumber }.count
        if (7...16).contains(digits) {
            for len in [3, 4, 2] { var i = 0; while i + len <= digits { out.append(.digits(i, len)); i += 1 } }
        }
        return out
    }

    /// Every (atom, produced text) pair for a record.
    static func all(_ e: Evaluator, _ body: (FieldAtom, String) -> Void) {
        for key in e.record.sortedKeys {
            for x in extracts(e.record[key]!) {
                if case .date = x {
                    for f in DateFormat.allCases { let a = FieldAtom(key, x, .date(f)); if let v = e.value(a) { body(a, v) } }
                } else if case .digits = x {
                    let a = FieldAtom(key, x); if let v = e.value(a) { body(a, v) }
                } else {
                    for t in Transform.textual { let a = FieldAtom(key, x, t); if let v = e.value(a), !v.isEmpty { body(a, v) } }
                }
            }
        }
    }
}
