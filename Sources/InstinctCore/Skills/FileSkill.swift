import Foundation

/// Renames and files things. The output of its rules is a path relative to the root.
public struct FileSkill: Codable, Hashable, Sendable {
    public var root: String
    /// Folders (relative to the root) it picks files up from. Files elsewhere are considered already dealt with.
    public var sources: [String]
    public var readsContents: Bool
    public var examples: [Example]
    public var rules: RuleSet
    public var narration = ""

    public struct Observation: Sendable {
        public var skill: FileSkill
        /// Things that happened which are deliberately not learned.
        public var ignored: [String]
        public var remaining: [FileEntry]
        public var records: [Record]
    }

    /// Learns from the same folder before and after. Files are followed by inode, so however someone
    /// chose to move or rename them, the result is what is learned.
    public static func learn(root: URL, before: [FileEntry], narration: String = "", contents: Bool = true, model: CostModel = CostModel()) throws -> Observation {
        let scanner = FileScanner(root), after = try scanner.scan()
        let now = Dictionary(after.map { ($0.inode, $0) }, uniquingKeysWith: { a, _ in a })
        let known = Set(before.map(\.inode))
        var moved: [(FileEntry, String)] = [], still: [FileEntry] = [], gone = 0
        for f in before {
            guard let a = now[f.inode] else { gone += 1; continue }
            if a.path != f.path { moved.append((f, a.path)) } else { still.append(f) }
        }
        var ignored: [String] = []
        if gone > 0 { ignored.append("\(gone) file\(gone == 1 ? " was" : "s were") deleted. INSTINCT never learns to delete.") }
        let new = after.filter { !known.contains($0.inode) }.count
        if new > 0 { ignored.append("\(new) new file\(new == 1 ? "" : "s") appeared. Creating files is not something I can learn yet.") }
        guard !moved.isEmpty else { throw InstinctError.nothingLearned("No files were moved or renamed while you were teaching.") }

        let sources = Array(Set(moved.map(\.0.folder))).sorted()
        let remaining = still.filter { sources.contains($0.folder) }
        let current = Dictionary(uniqueKeysWithValues: moved.map { ($0.0.inode, $0.1) })
        let records = scanner.records(moved.map(\.0) + remaining, contents: contents, at: current)
        let examples = moved.indices.map { Example(records[$0], moved[$0].1) }
        let rest = Array(records.dropFirst(moved.count))
        var skill = FileSkill(root: scanner.root.path, sources: sources, readsContents: contents, examples: examples,
                              rules: RuleSet(rules: [], unexplained: []), narration: narration)
        skill.relearn(universe: records, model: model)
        // If nothing it does depends on what is inside the files, stop opening them.
        let used = skill.rules.rules.flatMap { r in r.programs.flatMap { $0.value.fields } + r.conditions.flatMap { $0.value.all.map(\.field) } }
        if !used.contains(where: { $0.hasPrefix("text.") }) { skill.readsContents = false }
        return Observation(skill: skill, ignored: ignored, remaining: remaining, records: rest)
    }

    public mutating func relearn(universe: [Record] = [], model: CostModel = CostModel()) {
        let fields = Set((universe + examples.map(\.input)).flatMap(\.fields.keys))
        rules = Learner(model: Narration.apply(narration, to: model, fields: fields)).learn(examples, universe: universe)
    }

    public mutating func add(_ example: Example, universe: [Record] = [], model: CostModel = CostModel()) {
        examples.removeAll { $0.input == example.input }
        examples.append(example)
        relearn(universe: universe, model: model)
    }

    public func pending() throws -> ([FileEntry], [Record]) {
        let s = FileScanner(URL(fileURLWithPath: root))
        let files = try s.scan().filter { sources.contains($0.folder) }
        return (files, s.records(files, contents: readsContents))
    }

    /// Why this path may not be used, or nil when it is fine.
    public static func objection(to path: String) -> String? {
        let parts = path.components(separatedBy: "/")
        if path.isEmpty || path.hasPrefix("/") { return "The destination is outside the folder." }
        for p in parts {
            if p.isEmpty { return "Part of the destination is blank." }
            if p == "." || p == ".." { return "The destination is outside the folder." }
            if p.hasPrefix(".") { return "The destination would be hidden." }
            if p.contains(":") || p.contains("\0") { return "The name contains a character macOS does not allow." }
            if p.utf8.count > 255 { return "The name is too long." }
            if p.hasPrefix(" ") || p.hasSuffix(" ") { return "The name starts or ends with a space." }
        }
        return nil
    }
}
