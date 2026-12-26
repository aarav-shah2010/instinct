import Foundation

/// A calendar day with no time zone. Parsing is hand-written because `DateFormatter`
/// is far too slow for the inner loop of a synthesizer.
public struct Day: Codable, Hashable, Sendable {
    public var year: Int, month: Int, day: Int?

    public init?(year: Int, month: Int, day: Int?) {
        guard (1900...2199).contains(year), (1...12).contains(month) else { return nil }
        if let day {
            let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
            guard (1...lengths[month - 1]).contains(day) else { return nil }
        }
        self.year = year; self.month = month; self.day = day
    }
}

public enum DateOrder: String, Codable, Hashable, Sendable, CaseIterable {
    /// Year first, or a spelled-out month. There is only one way to read it.
    case plain
    /// `03/04/2026` is 4 March.
    case monthFirst
    /// `03/04/2026` is 3 April.
    case dayFirst
}

public enum DateFormat: String, Codable, Hashable, Sendable, CaseIterable {
    case isoDay = "yyyy-MM-dd", isoMonth = "yyyy-MM", year = "yyyy", month2 = "MM", day2 = "dd"
    case monthName = "MMMM", monthShort = "MMM", compact = "yyyyMMdd", compactMonth = "yyyyMM"
    case monthName_year = "MMMM yyyy", monthShort_year = "MMM yyyy", year_monthName = "yyyy MMMM"
    case usSlash = "MM/dd/yyyy", euSlash = "dd/MM/yyyy", usDash = "MM-dd-yyyy", euDash = "dd-MM-yyyy"
    case euDot = "dd.MM.yyyy", isoDot = "yyyy.MM.dd", isoUnder = "yyyy_MM_dd", underMonth = "yyyy_MM"
    case quarter = "'Q'Q", year_quarter = "yyyy-'Q'Q", year2 = "yy", month1 = "M", day1 = "d"
    case longUS = "MMMM d, yyyy", longEU = "d MMMM yyyy", shortEU = "d MMM yyyy", month_name = "MM-MMMM"

    static let names = ["January", "February", "March", "April", "May", "June", "July",
                        "August", "September", "October", "November", "December"]

    public func render(_ d: Day) -> String? {
        func p(_ n: Int, _ w: Int = 2) -> String {
            let s = String(n); return s.count >= w ? s : String(repeating: "0", count: w - s.count) + s
        }
        let y = p(d.year, 4), m = p(d.month), name = Self.names[d.month - 1]
        let short = String(name.prefix(3)), q = "Q\((d.month - 1) / 3 + 1)"
        switch self {
        case .isoMonth: return "\(y)-\(m)"
        case .year: return y
        case .month2: return m
        case .monthName: return name
        case .monthShort: return short
        case .compactMonth: return y + m
        case .monthName_year: return "\(name) \(y)"
        case .monthShort_year: return "\(short) \(y)"
        case .year_monthName: return "\(y) \(name)"
        case .underMonth: return "\(y)_\(m)"
        case .quarter: return q
        case .year_quarter: return "\(y)-\(q)"
        case .year2: return String(y.suffix(2))
        case .month1: return String(d.month)
        case .month_name: return "\(m)-\(name)"
        default: break
        }
        guard let day = d.day else { return nil }
        let dd = p(day)
        switch self {
        case .isoDay: return "\(y)-\(m)-\(dd)"
        case .day2: return dd
        case .day1: return String(day)
        case .compact: return y + m + dd
        case .usSlash: return "\(m)/\(dd)/\(y)"
        case .euSlash: return "\(dd)/\(m)/\(y)"
        case .usDash: return "\(m)-\(dd)-\(y)"
        case .euDash: return "\(dd)-\(m)-\(y)"
        case .euDot: return "\(dd).\(m).\(y)"
        case .isoDot: return "\(y).\(m).\(dd)"
        case .isoUnder: return "\(y)_\(m)_\(dd)"
        case .longUS: return "\(name) \(day), \(y)"
        case .longEU: return "\(day) \(name) \(y)"
        case .shortEU: return "\(day) \(short) \(y)"
        default: return nil
        }
    }

    public var label: String {
        switch self {
        case .isoDay: "2026-03-14"; case .isoMonth: "2026-03"; case .year: "year"; case .month2: "month number"
        case .day2, .day1: "day"; case .monthName: "month name"; case .monthShort: "short month"
        case .quarter: "quarter"; case .year_quarter: "2026-Q1"
        default: rawValue
        }
    }
}

public enum DateScanner {
    struct Token { var text: String; var isDigit: Bool; var end: Int; var start: Int }

    static func tokens(_ s: [Character]) -> [Token] {
        var out: [Token] = [], i = 0
        while i < s.count {
            let digit = s[i].isASCII && s[i].isNumber, letter = s[i].isLetter
            guard digit || letter else { i += 1; continue }
            var j = i + 1
            while j < s.count, digit ? (s[j].isASCII && s[j].isNumber) : s[j].isLetter { j += 1 }
            out.append(Token(text: String(s[i..<j]), isDigit: digit, end: j, start: i))
            i = j
        }
        return out
    }

    static func monthIndex(_ s: String) -> Int? {
        let l = s.lowercased()
        guard l.count >= 3 else { return nil }
        for (i, n) in DateFormat.names.enumerated() {
            let full = n.lowercased()
            if l == full || l == full.prefix(3) || (l == "sept" && i == 8) { return i + 1 }
        }
        return nil
    }

    /// Every date in the string, read with the given order, left to right.
    public static func scan(_ string: String, order: DateOrder) -> [Day] {
        let chars = Array(string), t = tokens(chars)
        var out: [Day] = [], i = 0
        func gap(_ a: Int, _ b: Int) -> String { String(chars[t[a].end..<t[b].start]) }
        func seps(_ a: Int) -> Bool {   // same single separator between three tokens
            guard a + 2 < t.count else { return false }
            let g = gap(a, a + 1)
            return g == gap(a + 1, a + 2) && ["-", "/", ".", "_", " "].contains(g)
        }
        while i < t.count {
            let a = t[i]
            if order == .plain {
                if a.isDigit, a.text.count == 8, let y = Int(a.text.prefix(4)),
                   let m = Int(a.text.dropFirst(4).prefix(2)), let d = Int(a.text.suffix(2)),
                   let day = Day(year: y, month: m, day: d), (1990...2099).contains(y) {
                    out.append(day); i += 1; continue
                }
                if a.isDigit, a.text.count == 4, let y = Int(a.text), (1990...2099).contains(y) {
                    if seps(i), t[i + 1].isDigit, t[i + 2].isDigit, t[i + 1].text.count <= 2, t[i + 2].text.count <= 2,
                       let m = Int(t[i + 1].text), let d = Int(t[i + 2].text), let day = Day(year: y, month: m, day: d) {
                        out.append(day); i += 3; continue
                    }
                    if i + 1 < t.count, t[i + 1].isDigit, t[i + 1].text.count == 2, ["-", "_"].contains(gap(i, i + 1)),
                       let m = Int(t[i + 1].text), let day = Day(year: y, month: m, day: nil) {
                        out.append(day); i += 2; continue
                    }
                }
                // 14 March 2026 / 14-Mar-2026
                if a.isDigit, a.text.count <= 2, i + 2 < t.count, let m = monthIndex(t[i + 1].text),
                   t[i + 2].isDigit, t[i + 2].text.count == 4, let y = Int(t[i + 2].text), let d = Int(a.text),
                   let day = Day(year: y, month: m, day: d) {
                    out.append(day); i += 3; continue
                }
                if !a.isDigit, let m = monthIndex(a.text) {
                    // March 14, 2026
                    if i + 2 < t.count, t[i + 1].isDigit, t[i + 1].text.count <= 2, t[i + 2].isDigit,
                       t[i + 2].text.count == 4, let d = Int(t[i + 1].text), let y = Int(t[i + 2].text),
                       let day = Day(year: y, month: m, day: d) {
                        out.append(day); i += 3; continue
                    }
                    // March 2026
                    if i + 1 < t.count, t[i + 1].isDigit, t[i + 1].text.count == 4, let y = Int(t[i + 1].text),
                       let day = Day(year: y, month: m, day: nil) {
                        out.append(day); i += 2; continue
                    }
                }
            } else if a.isDigit, a.text.count <= 2, seps(i), t[i + 1].isDigit, t[i + 1].text.count <= 2,
                      t[i + 2].isDigit, t[i + 2].text.count == 4, let x = Int(a.text), let y = Int(t[i + 1].text),
                      let yr = Int(t[i + 2].text) {
                let day = order == .monthFirst ? Day(year: yr, month: x, day: y) : Day(year: yr, month: y, day: x)
                if let day { out.append(day) }
                i += 3; continue
            }
            i += 1
        }
        return out
    }
}
