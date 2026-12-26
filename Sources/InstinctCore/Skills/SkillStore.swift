import Foundation

/// Skills on disk: one readable JSON file per version, never rewritten.
///
///     skills/<id>/v0001.json, v0002.json, …   every version ever
///     skills/<id>/head                        the version in use
public final class SkillStore: @unchecked Sendable {
    public let home: URL
    private let dir: URL, archive: URL, lock = NSRecursiveLock()

    public static var defaultHome: URL {
        if let p = ProcessInfo.processInfo.environment["INSTINCT_HOME"], !p.isEmpty { return URL(fileURLWithPath: p) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Instinct")
    }

    public init(home: URL = SkillStore.defaultHome) throws {
        self.home = home; dir = home.appendingPathComponent("skills"); archive = home.appendingPathComponent("archive")
        for d in [home, dir, archive] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
    }

    private func folder(_ id: UUID) -> URL { dir.appendingPathComponent(id.uuidString) }
    private func file(_ id: UUID, _ v: Int) -> URL { folder(id).appendingPathComponent(String(format: "v%04d.json", v)) }

    static let pretty: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; return e }()

    public func all() -> [Skill] {
        lock.withLock {
            ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).compactMap(UUID.init(uuidString:)).compactMap { try? head($0) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    public func head(_ id: UUID) throws -> Skill {
        try lock.withLock {
            if let t = try? String(contentsOf: folder(id).appendingPathComponent("head"), encoding: .utf8), let v = Int(t),
               let s = try? version(id, v) { return s }
            // The pointer is damaged or missing. The newest readable version is the best answer.
            guard let s = versions(id).last else { throw InstinctError.notFound("That skill no longer exists.") }
            return s
        }
    }

    public func version(_ id: UUID, _ v: Int) throws -> Skill { try JSONDecoder.instinct.decode(Skill.self, from: Data(contentsOf: file(id, v))) }

    public func versions(_ id: UUID) -> [Skill] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder(id).path)) ?? []).filter { $0.hasPrefix("v") }.sorted()
            .compactMap { Int($0.dropFirst().prefix(4)) }.compactMap { try? version(id, $0) }
    }

    /// Saves a new version. Refuses one that no longer reproduces everything it was ever taught.
    @discardableResult
    public func commit(_ skill: Skill, note: String) throws -> Skill {
        try lock.withLock {
            let lost = Self.unexplained(skill)
            guard lost.isEmpty else { throw InstinctError.wouldForget("This change contradicts something you taught earlier: \(lost.prefix(2).joined(separator: "; ")).") }
            var s = skill
            s.version = (versions(skill.id).last?.version ?? 0) + 1; s.note = note
            s.created = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded())
            try FileManager.default.createDirectory(at: folder(s.id), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try Self.pretty.encode(s).write(to: file(s.id, s.version), options: .atomic)
            try Data(String(s.version).utf8).write(to: folder(s.id).appendingPathComponent("head"), options: .atomic)
            return s
        }
    }

    /// Examples a skill fails to reproduce, in words.
    public static func unexplained(_ s: Skill) -> [String] {
        func check(_ r: RuleSet, _ ex: [Example]) -> [String] {
            ex.filter { r.predict($0.input).output != $0.output }.map { "\($0.input["name"] ?? $0.input.fields.values.sorted().first ?? "item") → \($0.output ?? "leave alone")" }
        }
        switch s.body {
        case .files(let f): return check(f.rules, f.examples)
        case .table(let t):
            return t.columns.flatMap { c -> [String] in if case .derive(let r) = c.kind { check(r, c.examples) } else { [] } } + (t.drop.map { check($0, t.dropExamples) } ?? [])
        default: return []
        }
    }

    /// Going back is itself a new version, so nothing is lost by it.
    public func rollback(_ id: UUID, to v: Int) throws -> Skill { try commit(try version(id, v), note: "Went back to version \(v)") }

    /// Moves the skill to the archive folder.
    public func remove(_ id: UUID) throws {
        try lock.withLock {
            let to = archive.appendingPathComponent(id.uuidString)
            if FileManager.default.fileExists(atPath: to.path) { try FileManager.default.moveItem(at: to, to: archive.appendingPathComponent(id.uuidString + "-" + UUID().uuidString.prefix(4))) }
            try FileManager.default.moveItem(at: folder(id), to: to)
        }
    }
    public func restore(_ id: UUID) throws { try lock.withLock { try FileManager.default.moveItem(at: archive.appendingPathComponent(id.uuidString), to: folder(id)) } }

    struct Package: Codable { var instinct = 1; var skill: Skill; var includesExamples: Bool }

    /// Without examples, the file holds the rule but not the names and values it was learned from.
    public func export(_ id: UUID, includingExamples: Bool) throws -> Data {
        var s = try head(id)
        s.permissions = Permissions()
        if !includingExamples {
            switch s.body {
            case .files(var f): f.examples = []; f.root = ""; f.narration = ""; f.rules.trim(); s.body = .files(f)
            case .table(var t):
                for i in t.columns.indices { t.columns[i].examples = []; if case .derive(var r) = t.columns[i].kind { r.trim(); t.columns[i].kind = .derive(r) } }
                t.dropExamples = []; t.drop?.trim(); t.narration = ""; s.body = .table(t)
            case .sequence(var q): q.demonstrations = []; s.body = .sequence(q)
            default: break
            }
        }
        return try Self.pretty.encode(Package(skill: s, includesExamples: includingExamples))
    }

    /// Imported skills arrive with no permissions and unapproved, whatever the file says.
    public func importSkill(_ d: Data) throws -> Skill {
        guard d.count < 20_000_000, let p = try? JSONDecoder.instinct.decode(Package.self, from: d) else { throw InstinctError.unreadable("This is not an INSTINCT skill file.") }
        if case .chain = p.skill.body { throw InstinctError.refused("Chains refer to other skills on the Mac they came from and cannot be imported.") }
        var s = p.skill; s.id = UUID(); s.approved = false; s.permissions = Permissions()
        if case .files(var f) = s.body { f.root = ""; s.body = .files(f) }
        return try commit(s, note: "Imported")
    }

    // Small state files next to the skills.
    public func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        (try? Data(contentsOf: home.appendingPathComponent(name + ".json"))).flatMap { try? JSONDecoder.instinct.decode(type, from: $0) } }
    public func save<T: Encodable>(_ v: T, _ name: String) throws {
        try lock.withLock { try Self.pretty.encode(v).write(to: home.appendingPathComponent(name + ".json"), options: .atomic) } }
}

extension RuleSet {
    /// Drops unlikely alternatives, which quote more of the original examples than the rule itself does.
    mutating func trim() {
        for i in rules.indices {
            rules[i].conditions = Array(rules[i].conditions.prefix(1)); rules[i].programs = Array(rules[i].programs.prefix(1)); rules[i].examples = []
            for k in rules[i].conditions.indices { rules[i].conditions[k].weight = 1 }
            for k in rules[i].programs.indices { rules[i].programs[k].weight = 1 }
        }
    }
}
