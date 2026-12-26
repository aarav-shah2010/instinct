import Foundation

/// A delimited text file, parsed without losing how it was written.
public struct Table: Codable, Hashable, Sendable {
    public var header: [String]
    public var rows: [[String]]
    public var delimiter: String = ","
    public var newline = "\n"
    public var bom = false

    public init(header: [String], rows: [[String]]) { self.header = header; self.rows = rows }

    public init(parsing raw: String) throws {
        var text = raw
        if text.hasPrefix("\u{FEFF}") { bom = true; text.removeFirst() }
        newline = text.contains("\r\n") ? "\r\n" : "\n"
        let firstLine = text.prefix { !$0.isNewline }
        delimiter = [",", ";", "\t", "|"].max { a, b in
            firstLine.components(separatedBy: a).count < firstLine.components(separatedBy: b).count } ?? ","
        if firstLine.components(separatedBy: ",").count >= firstLine.components(separatedBy: delimiter).count { delimiter = "," }
        let d = Character(delimiter)
        var all: [[String]] = [], row: [String] = [], cell = "", quoted = false
        var it = text.makeIterator(), pending = it.next()
        while let c = pending {
            pending = it.next()
            if quoted {
                if c == "\"" { if pending == "\"" { cell.append("\""); pending = it.next() } else { quoted = false } } else { cell.append(c) }
            } else if c == "\"", cell.isEmpty { quoted = true
            } else if c == d { row.append(cell); cell = ""
            } else if c.isNewline { row.append(cell); all.append(row); row = []; cell = ""
            } else { cell.append(c) }
        }
        guard !quoted else { throw InstinctError.unreadable("A quoted cell is never closed.") }
        if !cell.isEmpty || !row.isEmpty { row.append(cell); all.append(row) }
        while all.last == [""] { all.removeLast() }
        guard let h = all.first else { throw InstinctError.unreadable("The table is empty.") }
        guard Set(h).count == h.count else { throw InstinctError.unreadable("Two columns share a name. Rename one and try again.") }
        header = h
        rows = all.dropFirst().map { r in r.count >= h.count ? Array(r.prefix(h.count)) : r + Array(repeating: "", count: h.count - r.count) }
        if let bad = all.dropFirst().firstIndex(where: { $0.count > h.count }) {
            throw InstinctError.unreadable("Row \(bad + 1) has more cells than the header.")
        }
    }

    public var text: String {
        func cell(_ s: String) -> String {
            s.contains(delimiter) || s.contains("\"") || s.contains(where: \.isNewline) || s.hasPrefix(" ") || s.hasSuffix(" ")
                ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        return (bom ? "\u{FEFF}" : "") + ([header] + rows).map { $0.map(cell).joined(separator: delimiter) }.joined(separator: newline) + newline
    }

    public func record(_ i: Int) -> Record {
        Record(Dictionary(uniqueKeysWithValues: zip(header, rows[i]).map { ("col." + $0, $1) }))
    }
    public var records: [Record] { rows.indices.map(record) }
}

public enum InstinctError: Error, LocalizedError, Equatable {
    case unreadable(String), refused(String), notFound(String), nothingLearned(String), wouldForget(String), cancelled
    public var errorDescription: String? {
        switch self {
        case .unreadable(let s), .refused(let s), .notFound(let s), .nothingLearned(let s), .wouldForget(let s): s
        case .cancelled: "Stopped."
        }
    }
}
