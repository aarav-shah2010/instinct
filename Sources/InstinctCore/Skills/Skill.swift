import Foundation

public enum SkillBody: Codable, Hashable, Sendable {
    case files(FileSkill)
    case table(TableSkill)
    case windows(WindowSkill)
    case sequence(SequenceSkill)
    /// Runs other skills in order.
    case chain([UUID])

    public var kind: String {
        switch self { case .files: "Files"; case .table: "Table"; case .windows: "Windows"; case .sequence: "Steps"; case .chain: "Chain" }
    }
}

/// What a skill may touch. Written when it is taught, shown before approval, checked on every action.
public struct Permissions: Codable, Hashable, Sendable {
    public var folders: [String] = [], apps: [String] = []
    public init(folders: [String] = [], apps: [String] = []) { self.folders = folders; self.apps = apps }

    public func allows(path: String) -> Bool {
        folders.contains { path == $0 || path.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }
    }
}

public struct Skill: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// Things you can say or type to run it.
    public var phrases: [String]
    public var version: Int
    public var created: Date
    /// Why this version exists.
    public var note: String
    public var approved: Bool
    public var permissions: Permissions
    public var body: SkillBody
    public var format = 1

    public init(name: String, phrases: [String] = [], body: SkillBody, permissions: Permissions = Permissions(), note: String = "Taught") {
        id = UUID(); self.name = name; self.phrases = phrases; version = 1; created = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded())
        self.note = note; approved = false; self.permissions = permissions; self.body = body
    }

    public var exampleCount: Int {
        switch body {
        case .files(let f): f.examples.count
        case .table(let t): (t.columns.map(\.examples.count) + [t.dropExamples.count]).max() ?? 0
        case .windows: 1
        case .sequence(let s): s.demonstrations.count
        case .chain(let c): c.count
        }
    }

    /// log10 of the programs that still fit. Zero means there is only one reading left.
    public var openness: Double {
        switch body {
        case .files(let f): f.rules.rules.map(\.log10Size).max() ?? 0
        case .table(let t): t.columns.compactMap { if case .derive(let r) = $0.kind { r.rules.map(\.log10Size).max() } else { nil } }.max() ?? 0
        case .sequence(let s): Double(s.unsure.count)
        default: 0
        }
    }

    /// The probability the skill gives its own best reading, averaged over rules. This is what the app draws.
    public var certainty: Double {
        func sure(_ r: RuleSet) -> [Double] {
            r.rules.map { rule in
                rule.programs.isEmpty ? 1 :
                // Programs that differ in form but agree on every example's neighbours are not real doubt; use top mass.
                rule.programs.prefix(1).reduce(0) { $0 + $1.weight } }
        }
        let all: [Double] = switch body {
        case .files(let f): sure(f.rules)
        case .table(let t): t.columns.flatMap { c -> [Double] in if case .derive(let r) = c.kind { sure(r) } else { [] } }
        case .sequence(let s): [s.unsure.isEmpty ? 1 : 0.5]
        default: [1]
        }
        return all.isEmpty ? 1 : all.reduce(0, +) / Double(all.count)
    }
}
