import Foundation

/// What INSTINCT knows about one thing it might act on: a file, a table row, a clipboard.
/// Field names are namespaced: `name`, `ext`, `text.Vendor`, `col.Price`.
public struct Record: Codable, Hashable, Sendable {
    public var fields: [String: String]

    public init(_ fields: [String: String]) {
        // macOS hands out decomposed file names; users type composed ones. Normalise once, here.
        self.fields = fields.mapValues { $0.precomposedStringWithCanonicalMapping }
    }

    public subscript(_ key: String) -> String? { fields[key] }
    public var sortedKeys: [String] { fields.keys.sorted() }
}

extension Record {
    /// What this item might look like another day. Used only to notice when two readings that agree on everything
    /// in front of us would part ways later: a one-digit number, a longer name, lower case, words run together.
    func variations() -> [Record] {
        func each(_ f: (String) -> String) -> Record { Record(fields.mapValues(f)) }
        func digits(_ s: String, _ to: (String) -> String) -> String {
            var out = "", run = ""
            for c in s + "\0" { if c.isASCII, c.isNumber { run.append(c) } else { if !run.isEmpty { out += to(run); run = "" }; if c != "\0" { out.append(c) } } }
            return out }
        return [each { digits($0) { $0.count <= 3 ? "7" : $0 } }, each { digits($0) { $0.count <= 3 ? "512" : $0 } }, each { $0.lowercased() },
                each { $0.isEmpty || $0.first!.isNumber ? $0 : $0 + " Extra" }, each { $0.isEmpty || $0.first!.isNumber ? $0 : "Extra " + $0 }]
    }
}

/// One thing the user showed us. `output == nil` means "leave this one alone".
public struct Example: Codable, Hashable, Sendable {
    public enum Source: String, Codable, Sendable { case demonstration, answer, correction }
    public var input: Record
    public var output: String?
    public var source: Source

    public init(_ input: Record, _ output: String?, source: Source = .demonstration) {
        self.input = input
        self.output = output?.precomposedStringWithCanonicalMapping
        self.source = source
    }
}
