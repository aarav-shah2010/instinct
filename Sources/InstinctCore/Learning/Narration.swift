import Foundation

/// Turns what the user says while teaching into nudges on the prior. Deterministic and local.
/// Words can only make a reading likelier; they can never override what was actually demonstrated.
public enum Narration {
    public static func apply(_ text: String, to model: CostModel, fields: Set<String>) -> CostModel {
        var m = model
        let words = Text.words(text.lowercased()), set = Set(words), phrase = " " + words.joined(separator: " ") + " "
        guard !words.isEmpty else { return m }
        func nudge(_ f: String, _ by: Double) { m.hints[f, default: 0] += by }
        func says(_ w: String...) -> Bool { w.contains { phrase.contains(" \($0) ") } }

        if says("month", "monthly", "months") { ["yyyy-MM", "MMMM", "MM", "MMM", "MMMM yyyy", "MM-MMMM"].forEach { nudge("fmt.\($0)", -1.5) } }
        if says("year", "yearly", "years") { nudge("fmt.yyyy", -1.5) }
        if says("quarter", "quarterly") { nudge("fmt.'Q'Q", -2); nudge("fmt.yyyy-'Q'Q", -2) }
        if says("modified", "last changed", "last edited") { nudge("from.modified", -2.5) }
        if says("created") { nudge("from.created", -2.5) }
        if says("file name", "filename", "in the name", "from the name") { nudge("from.name", -1.5) }
        if says("inside", "contents", "content", "in the document", "in the file") { nudge("from.text", -1.5) }
        if says("day first", "european", "british") { nudge("order.dayFirst", -3) }
        if says("month first", "american") { nudge("order.monthFirst", -3) }
        if says("lowercase", "lower case") { nudge("t.lower", -1); nudge("t.kebab", -1); nudge("t.snake", -1) }
        if says("uppercase", "upper case", "all caps", "capitals") { nudge("t.upper", -1) }
        if says("times", "multiply", "multiplied", "product", "total", "tax", "vat", "percent") { nudge("math", -1.5); nudge("math.number", -0.5) }
        if says("round", "rounded", "cents") { nudge("math.natural", 2) }
        if says("everything", "all files", "every file", "all of them", "anything") { nudge("guard.always", -2.5) }
        for f in fields {
            let label = Text.words((f.split(separator: ".", maxSplits: 1).last.map(String.init) ?? f).lowercased())
            if !label.isEmpty, f.contains("."), label.allSatisfy(set.contains) { nudge("is." + f, -2) }
        }
        for w in set where w.count >= 3 {
            nudge("guard:" + w, -1.8)
            if w.hasSuffix("s") { nudge("guard:" + w.dropLast(), -1.8) } else { nudge("guard:" + w + "s", -1.8) }
        }
        return m
    }
}

extension CostModel {
    func guardHint(_ p: Predicate) -> Double {
        switch p {
        case .equals(_, let v): return hints["guard:" + v.lowercased()] ?? 0
        case .contains(_, let w): return hints["guard:" + w] ?? 0
        default: return 0
        }
    }
}
