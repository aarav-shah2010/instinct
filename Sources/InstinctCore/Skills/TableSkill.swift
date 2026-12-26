import Foundation

public struct TableSkill: Codable, Hashable, Sendable {
    public struct Column: Codable, Hashable, Sendable {
        public enum Kind: Codable, Hashable, Sendable {
            /// Copied from an input column, possibly under a new name.
            case keep(String)
            /// Computed from the row.
            case derive(RuleSet)
        }
        public var name: String
        public var kind: Kind
        public var examples: [Example]
        /// When a rule leaves a row alone, fall back to this input column.
        public var fallback: String?
    }
    public struct Sort: Codable, Hashable, Sendable { public var column: String; public var descending: Bool }

    public var inputHeader: [String]
    public var columns: [Column]
    /// Rows this matches are removed.
    public var dropExamples: [Example] = []
    public var drop: RuleSet?
    public var sort: Sort?
    public var narration = ""

    // MARK: Learning

    /// Learns from a table before and after someone worked on it. They may have stopped part-way:
    /// rows below the last one they touched are treated as not yet shown, not as shown-to-be-unchanged.
    public static func learn(before: Table, after: Table, narration: String = "", model base: CostModel = CostModel()) throws -> TableSkill {
        guard before != after else { throw InstinctError.nothingLearned("The table did not change while you were teaching.") }
        guard !before.rows.isEmpty else { throw InstinctError.nothingLearned("The table had no rows to learn from.") }
        let model = Narration.apply(narration, to: base, fields: Set(before.header.map { "col." + $0 }))
        let shared = after.header.filter(before.header.contains)
        let match = align(before, after, shared)

        // Renamed columns: a new name over old values.
        var renamed: [String: String] = [:]
        let missing = before.header.filter { !after.header.contains($0) }
        for (a, name) in after.header.enumerated() where !before.header.contains(name) {
            for old in missing where !renamed.values.contains(old) {
                let o = before.header.firstIndex(of: old)!
                let pairs = match.enumerated().compactMap { i, b in b.map { (after.rows[i][a], before.rows[$0][o]) } }
                // Some cells may have been edited as well as the heading; half is plenty to recognise it by.
                let same = pairs.filter { $0.0 == $0.1 && !$0.0.isEmpty }.count
                if pairs.count > 1, same * 2 >= pairs.count { renamed[name] = old }
            }
        }

        let records = before.records
        var columns: [Column] = []
        for (a, name) in after.header.enumerated() {
            let source = renamed[name] ?? (before.header.contains(name) ? name : nil)
            let s = source.flatMap(before.header.firstIndex)
            var shown: [(Int, String)] = []
            for (i, b) in match.enumerated() { if let b { shown.append((b, after.rows[i][a])) } }
            let touched = shown.filter { b, v in s.map { before.rows[b][$0] != v } ?? !v.isEmpty }
            guard let last = touched.map(\.0).max() else {
                if let source { columns.append(Column(name: name, kind: .keep(source), examples: [], fallback: nil)) }
                continue   // an empty new column teaches nothing
            }
            let examples = shown.filter { $0.0 <= last }.sorted { $0.0 < $1.0 }.map { Example(records[$0.0], $0.1) }
            let rules = Learner(model: model, alwaysCost: 0).learn(examples, universe: records)
            columns.append(Column(name: name, kind: .derive(rules), examples: examples, fallback: source))
        }

        var skill = TableSkill(inputHeader: before.header, columns: columns, narration: narration)
        let kept = Set(match.compactMap { $0 }), gone = before.rows.indices.filter { !kept.contains($0) }
        if let last = gone.max(), after.rows.count < before.rows.count {
            skill.dropExamples = before.rows.indices.filter { $0 <= last }.map { Example(records[$0], kept.contains($0) ? nil : "drop") }
            // Which rows go is a pure question of guards; the "program" is a constant.
            skill.drop = Learner(model: model, alwaysCost: 6).learn(skill.dropExamples, universe: records)
        }
        skill.sort = findSort(after, order: match)
        guard skill.columns.contains(where: { if case .keep(let s) = $0.kind { s != $0.name } else { true } })
                || skill.drop != nil || skill.sort != nil || skill.columns.map(\.name) != before.header else {
            throw InstinctError.nothingLearned("I could not tell what changed in the table.")
        }
        return skill
    }

    /// For each row afterwards, the row it came from.
    static func align(_ b: Table, _ a: Table, _ shared: [String]) -> [Int?] {
        let bi = shared.map { b.header.firstIndex(of: $0)! }, ai = shared.map { a.header.firstIndex(of: $0)! }
        guard !shared.isEmpty else { return a.rows.indices.map { $0 < b.rows.count ? $0 : nil } }
        func bk(_ r: Int) -> [String] { bi.map { b.rows[r][$0] } }
        func ak(_ r: Int) -> [String] { ai.map { a.rows[r][$0] } }
        // Same number of rows, mostly the same content in place: nobody moved anything.
        if a.rows.count == b.rows.count {
            let still = a.rows.indices.filter { i in zip(ak(i), bk(i)).contains { $0 == $1 && !$0.isEmpty } }.count
            let exact = a.rows.indices.filter { ak($0) == bk($0) }.count
            if exact * 2 > a.rows.count || (still == a.rows.count && a.rows.count < 3) { return a.rows.indices.map { $0 } }
        }
        var byKey: [[String]: [Int]] = [:]
        for i in b.rows.indices.reversed() { byKey[bk(i), default: []].append(i) }
        var out = [Int?](repeating: nil, count: a.rows.count), used = Set<Int>()
        for i in a.rows.indices { if let k = byKey[ak(i)]?.popLast() { out[i] = k; used.insert(k) } }
        // Edited rows: the closest unused row, preferring one near where we are.
        var prior = -1
        for i in a.rows.indices {
            if let o = out[i] { prior = o; continue }
            let mine = ak(i)
            var best: (Int, Double)?
            for k in b.rows.indices where !used.contains(k) {
                let same = Double(zip(mine, bk(k)).filter { $0 == $1 && !$0.isEmpty }.count)
                let score = same - 0.001 * Double(abs(k - (prior + 1)))
                if score > (best?.1 ?? -0.5) { best = (k, score) }
            }
            if let (k, s) = best, s > 0.4 || a.rows.count == b.rows.count { out[i] = k; used.insert(k); prior = k }
        }
        return out
    }

    static func compare(_ x: String, _ y: String) -> ComparisonResult {
        if let a = Amount.parse(x)?.value, let b = Amount.parse(y)?.value { return a < b ? .orderedAscending : a > b ? .orderedDescending : .orderedSame }
        return x.compare(y, options: [.numeric, .caseInsensitive])
    }

    static func findSort(_ a: Table, order: [Int?]) -> Sort? {
        let o = order.compactMap { $0 }
        guard a.rows.count > 2, zip(o, o.dropFirst()).contains(where: { $0 > $1 }) else { return nil }
        for (c, name) in a.header.enumerated() {
            let v = a.rows.map { $0[c] }
            guard Set(v).count > 1 else { continue }
            let steps = zip(v, v.dropFirst()).map(compare)
            if !steps.contains(.orderedDescending) { return Sort(column: name, descending: false) }
            if !steps.contains(.orderedAscending) { return Sort(column: name, descending: true) }
        }
        return nil
    }

    // MARK: Applying

    public struct Cell: Hashable, Sendable {
        public var text: String, confidence: Double, changed: Bool
        public var alternatives: [String]
    }
    public struct Result: Sendable {
        public var table: Table
        /// Input row index for each output row.
        public var origin: [Int]
        public var cells: [[Cell]]
        public var dropped: [(row: Int, confidence: Double)]
        public var problems: [String]
    }

    public func apply(_ t: Table, gate: Double = 0) throws -> Result {
        let need = Set(columns.flatMap { c -> [String] in
            switch c.kind {
            case .keep(let s): return [s]
            case .derive(let r): return r.rules.flatMap { $0.programs.first?.value.fields ?? [] }.map { String($0.dropFirst(4)) }
            }
        })
        let absent = need.subtracting(t.header).sorted()
        guard absent.isEmpty else {
            throw InstinctError.refused("This table has no column called \(absent.map { "“\($0)”" }.joined(separator: " or ")). The skill was taught on a different layout.")
        }
        var rows: [(origin: Int, cells: [Cell])] = [], dropped: [(Int, Double)] = [], problems: [String] = []
        let made = Set(columns.filter { $0.fallback == nil }.compactMap { if case .derive = $0.kind { $0.name } else { nil } }).intersection(t.header)
        let extra = t.header.filter { !inputHeader.contains($0) && !made.contains($0) }
        var differ = 0
        if !extra.isEmpty { problems.append("New column\(extra.count > 1 ? "s" : "") kept as is: \(extra.joined(separator: ", ")).") }
        for i in t.rows.indices {
            let r = t.record(i)
            if let p = drop?.predict(r), p.output != nil { dropped.append((i, p.confidence)); continue }
            var cells: [Cell] = []
            for c in columns {
                switch c.kind {
                case .keep(let s): cells.append(Cell(text: r["col." + s] ?? "", confidence: 1, changed: false, alternatives: []))
                case .derive(let rules):
                    // A column this skill adds may already be there from last time. Fill the gaps; what is written stays.
                    if made.contains(c.name), let have = r["col." + c.name], !have.isEmpty {
                        if let o = rules.predict(r).output, o != have { differ += 1 }
                        cells.append(Cell(text: have, confidence: 1, changed: false, alternatives: [])); continue }
                    let p = rules.predict(r), old = c.fallback.flatMap { r["col." + $0] } ?? ""
                    let v = p.output ?? old
                    // An uncertain cell keeps its old value and is reported, never guessed silently.
                    let ok = p.confidence >= gate && p.rule != nil
                    let shown = ok ? v : old
                    cells.append(Cell(text: shown, confidence: p.rule == nil ? 0 : p.confidence, changed: shown != old,
                                      alternatives: ([v] + p.alternatives.compactMap(\.output)).filter { $0 != shown }))
                }
            }
            for x in extra { cells.append(Cell(text: r["col." + x] ?? "", confidence: 1, changed: false, alternatives: [])) }
            rows.append((i, cells))
        }
        if differ > 0 { problems.append("\(differ) cell\(differ == 1 ? "" : "s") already said something else and \(differ == 1 ? "was" : "were") kept.") }
        let header = columns.map(\.name) + extra
        if let sort, let c = header.firstIndex(of: sort.column) {
            rows = rows.enumerated().sorted { x, y in
                let o = Self.compare(x.element.cells[c].text, y.element.cells[c].text)
                return o == .orderedSame ? x.offset < y.offset : (o == .orderedAscending) != sort.descending
            }.map(\.element)
        }
        var out = Table(header: header, rows: rows.map { $0.cells.map(\.text) })
        out.delimiter = t.delimiter; out.newline = t.newline; out.bom = t.bom
        return Result(table: out, origin: rows.map(\.origin), cells: rows.map(\.cells), dropped: dropped, problems: problems)
    }

    /// Adds one corrected cell and relearns that column. Every earlier example still has to hold.
    public mutating func correct(column: String, input: Record, output: String, model base: CostModel = CostModel()) throws {
        guard let c = columns.firstIndex(where: { $0.name == column }) else { throw InstinctError.notFound("There is no column called “\(column)”.") }
        let model = Narration.apply(narration, to: base, fields: Set(input.fields.keys))
        var ex = columns[c].examples.filter { $0.input != input }
        ex.append(Example(input, output, source: .correction))
        columns[c].examples = ex
        if case .keep(let s) = columns[c].kind { columns[c].fallback = s }
        columns[c].kind = .derive(Learner(model: model, alwaysCost: 0).learn(ex))
    }
}
