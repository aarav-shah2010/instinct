import Foundation

/// Says what a learned rule does, in words and in pieces the interface can draw.
public enum Explain {
    public enum Piece: Hashable, Sendable {
        case text(String)
        /// Something that changes from item to item.
        case slot(String)
    }

    public static func field(_ f: String) -> String {
        switch f {
        case "name": "file name"; case "ext": "extension"; case "modified": "date modified"; case "created": "date created"
        case "folder": "folder"; case "text.title": "first line"
        default: f.split(separator: ".", maxSplits: 1).last.map(String.init) ?? f
        }
    }

    static func ordinal(_ i: Int) -> String {
        i == -1 ? "last" : i == -2 ? "second to last" : i < 0 ? "\(-i)th from last" : ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth"][min(i, 7)] }

    public static func atom(_ a: FieldAtom) -> String {
        var s = field(a.field)
        switch a.extract {
        case .whole: break
        case .token(let c, let i): s = "\(ordinal(i)) \(c == .digits ? "number" : "word") of \(s)"
        case .piece(let d, let i): s = "\(ordinal(i)) part of \(s) split at “\(d == " " ? "space" : d.trimmingCharacters(in: .whitespaces))”"
        case .after(let d): s = "\(s) after “\(d)”"
        case .beforeLast(let d): s = "\(s) before the last “\(d)”"
        case .date(let i, let o): s = (i == 0 && !["name", "text.title"].contains(a.field) ? s : (i == 0 ? "" : ordinal(i) + " ") + "date in \(s)") + (o == .dayFirst ? ", day first" : o == .monthFirst ? ", month first" : "")
            if a.field == "modified" { s = "date modified" }
        case .digits(let a, let n): s = "digits \(a + 1)–\(a + n) of \(s)"
        }
        switch a.transform {
        case .identity: return s
        case .date(let f): return "\(s) as \(f.label)"
        case .lower: return s + ", lowercase"; case .upper: return s + ", uppercase"; case .title: return s + ", capitalised"
        case .hyphenate, .kebab: return s + ", hyphenated"; case .underscore, .snake: return s + ", underscored"; case .squash: return s + ", no spaces"; case .spaced: return s + ", with spaces"
        case .initial: return "initial of \(s)"; case .initials: return "initials of \(s)"
        case .amount: return s + " as a plain number"; case .wholeAmount: return s + " without decimals"; case .pad(let n): return s + ", \(n) digits"
        }
    }

    public static func pieces(_ p: Program) -> [Piece] {
        switch p {
        case .concat(let atoms):
            if atoms.isEmpty { return [.text("blank")] }
            return atoms.map { switch $0 { case .const(let s): .text(s); case .field(let f): .slot(atom(f)) } }
        case .arithmetic(let a):
            let r: Piece = switch a.right { case .field(let f): .slot(field(f)); case .number(let n): .text(NumberStyle().render(n)) }
            var out: [Piece] = [.slot(field(a.left)), .text(" \(a.op.rawValue) "), r]
            if let f = a.factor { out += [.text(" × " + NumberStyle().render(f))] }
            if let d = a.style.decimals { out.append(.text(d == 0 ? ", rounded" : ", \(d) decimals")) }
            return out
        }
    }

    public static func sentence(_ p: Program) -> String { pieces(p).map { switch $0 { case .text(let s): s; case .slot(let s): "{\(s)}" } }.joined() }

    public static func predicate(_ p: Predicate) -> String {
        switch p {
        case .equals("ext", let v): "it is a .\(v) file"
        case .equals(let f, let v): "\(field(f)) is “\(v)”"
        case .contains("name", let w): "the name contains “\(w)”"
        case .contains(let f, let w): "\(field(f)) contains “\(w)”"
        case .has(let f): "it has a \(field(f))"
        case .missing(let f): "\(field(f)) is blank"
        case .shape(let f, let s): "\(field(f)) looks like “\(s)”"
        case .atLeast(let f, let n): "\(field(f)) is \(NumberStyle().render(n)) or more"
        case .below(let f, let n): "\(field(f)) is under \(NumberStyle().render(n))"
        }
    }
    public static func condition(_ c: Condition, thing: String) -> String {
        c.all.isEmpty ? "For every \(thing)" : "When " + c.all.map(predicate).joined(separator: " and ") }

    /// When a rule applies, including the facts it cannot work without. A file that lacks them is left alone, and that should be no surprise.
    public static func when(_ r: Rule, thing: String) -> String {
        if r.isException { return (r.conditions.first.map { condition($0.value, thing: thing) } ?? "").replacingOccurrences(of: "When ", with: "Except when ") }
        let c = r.conditions.first?.value ?? .always, told = Set(c.all.map(\.field))
        let need = (r.programs.first?.value.fields ?? []).filter { $0.hasPrefix("text.") && $0 != "text.title" && !told.contains($0) }.map(field).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        guard !need.isEmpty else { return condition(c, thing: thing) }
        return condition(c, thing: thing) + (c.all.count > 0 && !condition(c, thing: thing).contains("it is a") ? " and it has " : " with ") + need.map { "“\($0)”" }.joined(separator: " and ") + " written inside" }

    /// One line per rule, for lists and the command line.
    public static func skill(_ s: Skill) -> [String] {
        func rules(_ r: RuleSet, _ thing: String, _ verb: String) -> [String] {
            r.rules.map { "\(when($0, thing: thing)): \($0.programs.first.map { verb + sentence($0.value) } ?? "leave it alone")" } }
        switch s.body {
        case .files(let f): return rules(f.rules, "file", "move to ")
        case .table(let t):
            var out = t.columns.flatMap { c -> [String] in
                switch c.kind {
                case .keep(let k): return k == c.name ? [] : ["Rename column “\(k)” to “\(c.name)”"]
                case .derive(let r): return rules(r, "row", "\(c.name) = ") } }
            if let d = t.drop { out += d.rules.map { "\(condition($0.conditions.first?.value ?? .always, thing: "row")): remove the row" } }
            let used = Set(t.columns.compactMap { if case .keep(let k) = $0.kind { k } else { $0.fallback } })
            let cut = t.inputHeader.filter { !used.contains($0) }
            if !cut.isEmpty { out.append("Remove column\(cut.count > 1 ? "s" : "") \(cut.map { "“\($0)”" }.joined(separator: ", "))") }
            if let o = t.sort { out.append("Sort by \(o.column), \(o.descending ? "highest" : "lowest") first") }
            return out
        case .windows(let w): return w.slots.map { "\($0.appName): \($0.frame.spoken)" }
        case .sequence(let q):
            return q.steps.map { st in
                switch st.action {
                case .press(let e): return "Press \(e.spoken)"
                case .key(let k): return "Press \(k)"
                case .activate(let a): return "Switch to \(a)"
                case .enter(let e, _):
                    switch st.text { case .constant(let c)?: return "Type “\(c)” into \(e.spoken)"; case .input(let n)?: return "Type {\(n)} into \(e.spoken)"
                    case .computed(let r)?: return "Type \(r.rules.first?.programs.first.map { sentence($0.value) } ?? "") into \(e.spoken)"; case nil: return "Type into \(e.spoken)" }
                }
            }
        case .chain(let c): return ["Runs \(c.count) skills in order"]
        }
    }

    /// A reasonable first name for a skill, so nobody faces an empty box.
    public static func suggestName(_ b: SkillBody) -> String {
        switch b {
        case .files(let f):
            guard let r = f.rules.rules.first(where: { !$0.isException }) else { return "File things" }
            var what = "files"
            for p in r.conditions.first?.value.all ?? [] {
                switch p { case .equals("ext", let v): what = what == "files" ? "\(v.uppercased())s" : what
                case .contains(_, let w): what = w.hasSuffix("s") ? w : w + "s"; default: break } }
            if case .concat(let atoms)? = r.programs.first?.value, case .const(let c)? = atoms.first, c.contains("/") { return "File \(what) into \(c.split(separator: "/")[0])" }
            return (f.rules.rules.count > 1 ? "Sort " : "Rename ") + what
        case .table(let t):
            let made = t.columns.filter { if case .derive = $0.kind { $0.fallback == nil } else { false } }.map(\.name)
            let fixed = t.columns.filter { if case .derive = $0.kind { $0.fallback != nil } else { false } }.map(\.name)
            if let m = made.first { return "Fill in \(made.count == 1 ? m : "\(m) and more")" }
            if let m = fixed.first { return "Clean up \(fixed.count == 1 ? m : "\(m) and more")" }
            return "Tidy the table"
        case .windows(let w): return "Arrange " + w.slots.map(\.appName).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.prefix(3).joined(separator: ", ")
        case .sequence(let s):
            for st in s.steps.reversed() { if case .press(let e) = st.action, !e.label.isEmpty { return e.label } }; return "Repeat steps"
        case .chain: return "Do it all"
        }
    }
}
