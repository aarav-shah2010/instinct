import Foundation

/// The whole loop — teach, question, preview, approve, run, correct — with no interface attached.
/// The app, the command line and the benchmark all go through here.
public final class Studio: @unchecked Sendable {
    public let store: SkillStore, runner: Runner
    public var planner = Planner()
    public private(set) var prior: CostModel
    public private(set) var router: Router
    public private(set) var habits: Habits
    private let lock = NSRecursiveLock()

    public init(home: URL = SkillStore.defaultHome) throws {
        store = try SkillStore(home: home); runner = try Runner(home: home)
        prior = store.load(CostModel.self, "prior") ?? CostModel()
        router = store.load(Router.self, "phrases") ?? Router()
        habits = store.load(Habits.self, "habits") ?? Habits()
    }

    /// A skill being taught. Nothing is saved until `approve`.
    public struct Draft: Sendable {
        public var skill: Skill
        /// Items the lesson did not cover: what the skill would act on next.
        public var universe: [Record]
        public var files: [FileEntry] = []
        public var notes: [String] = []
        /// The first thing shown, kept so the personal prior can learn from how it was resolved.
        public var first: Example?
        public var questionsAsked = 0
        public var question: Question?
        public init(skill: Skill, universe: [Record], files: [FileEntry] = [], notes: [String] = [], first: Example? = nil) { self.skill = skill; self.universe = universe; self.files = files; self.notes = notes; self.first = first }
        /// For tables, the column the question is about.
        public internal(set) var column: String?
    }

    // MARK: Teaching

    public func teachFiles(root: URL, before: [FileEntry], narration: String = "") throws -> Draft {
        let o = try FileSkill.learn(root: root, before: before, narration: narration, model: prior)
        var s = Skill(name: Explain.suggestName(.files(o.skill)), body: .files(o.skill), permissions: Permissions(folders: [o.skill.root]))
        s.phrases = [s.name]
        var d = Draft(skill: s, universe: o.records, files: o.remaining, notes: o.ignored, first: o.skill.examples.first)
        d.question = Learner.question(o.skill.rules, o.records, known: o.skill.examples); return d
    }

    /// Teaching by typing: some items have a new name written next to them, the rest are open. Cheap enough to call on every keystroke.
    /// `base` is the skill so far, when the lesson continues one that was started by demonstration.
    public func draftFiles(root: URL, base: Skill? = nil, files: [FileEntry], records: [Record], edits: [Int: String?], answered: Set<Int> = [], narration: String = "") throws -> Draft {
        guard !edits.isEmpty || base != nil else { throw InstinctError.nothingLearned("Type a new name for one file first.") }
        let mine = edits.keys.sorted().filter(records.indices.contains).map { i in Example(records[i], edits[i]!, source: answered.contains(i) ? .answer : .demonstration) }
        var f: FileSkill
        if case .files(let b)? = base?.body { f = b; let new = Set(mine.map(\.input)); f.examples = b.examples.filter { !new.contains($0.input) } + mine; if !narration.isEmpty { f.narration = narration } }
        else { f = FileSkill(root: root.real.path, sources: Array(Set(edits.keys.filter(files.indices.contains).map { files[$0].folder })).sorted(), readsContents: true, examples: mine, rules: RuleSet(rules: [], unexplained: []), narration: narration) }
        f.relearn(universe: records, model: prior)
        let used = f.rules.rules.flatMap { r in r.programs.flatMap { $0.value.fields } + r.conditions.flatMap { $0.value.all.map(\.field) } }
        f.readsContents = used.contains { $0.hasPrefix("text.") }
        var s = base ?? Skill(name: "", body: .files(f), permissions: Permissions(folders: [f.root]))
        s.body = .files(f); if base == nil { s.name = Explain.suggestName(s.body); s.phrases = [s.name] }
        var d = Draft(skill: s, universe: records, files: files, first: f.examples.first { $0.source == .demonstration }); d.questionsAsked = answered.count
        ask(&d); return d
    }

    /// The same for a table. Only cells someone typed count as shown; `edits` maps column to row to text.
    public func draftTable(_ before: Table, newColumns: [String], edits: [String: [Int: String]], path: URL?, answered: Int = 0, narration: String = "") throws -> Draft {
        guard edits.contains(where: { !$0.value.isEmpty }) else { throw InstinctError.nothingLearned("Type what one cell should say first.") }
        let records = before.records, model = Narration.apply(narration, to: prior, fields: Set(before.header.map { "col." + $0 }))
        let columns = (before.header + newColumns).compactMap { name -> TableSkill.Column? in
            let old = before.header.contains(name) ? name : nil
            guard let e = edits[name], !e.isEmpty else { return old.map { .init(name: $0, kind: .keep($0), examples: [], fallback: nil) } }
            let ex = e.keys.sorted().filter(records.indices.contains).map { Example(records[$0], e[$0]!) }
            return .init(name: name, kind: .derive(Learner(model: model, alwaysCost: 0).learn(ex, universe: records)), examples: ex, fallback: old) }
        let t = TableSkill(inputHeader: before.header, columns: columns, narration: narration)
        var s = Skill(name: Explain.suggestName(.table(t)), body: .table(t), permissions: Permissions(folders: path.map { [$0.real.deletingLastPathComponent().path] } ?? []))
        s.phrases = [s.name]
        var d = Draft(skill: s, universe: records, first: columns.first { !$0.examples.isEmpty }?.examples.first); d.questionsAsked = answered
        ask(&d); return d
    }

    public func teachTable(path: URL, before: Table, narration: String = "") throws -> Draft {
        guard let text = try? String(contentsOf: path, encoding: .utf8) else { throw InstinctError.unreadable("\(path.lastPathComponent) is not a UTF-8 text table.") }
        return try teachTable(before: before, after: Table(parsing: text), path: path, narration: narration)
    }
    public func teachTable(before: Table, after: Table, path: URL?, narration: String = "") throws -> Draft {
        let t = try TableSkill.learn(before: before, after: after, narration: narration, model: prior)
        var s = Skill(name: Explain.suggestName(.table(t)), body: .table(t),
                      permissions: Permissions(folders: path.map { [$0.real.deletingLastPathComponent().path] } ?? []))
        s.phrases = [s.name]
        let first = t.columns.first { !$0.examples.isEmpty }?.examples.first
        var d = Draft(skill: s, universe: before.records, first: first)
        ask(&d); return d
    }
    public func teachWindows(before: [WindowState], after: [WindowState]) throws -> Draft {
        let w = try WindowSkill.learn(before: before, after: after)
        var s = Skill(name: Explain.suggestName(.windows(w)), body: .windows(w), permissions: Permissions(apps: Array(Set(w.slots.map(\.app))).sorted()))
        s.phrases = [s.name]; return Draft(skill: s, universe: [])
    }
    public func teachSequence(_ demos: [[UIEvent]], narration: String = "", decided: [Int: Bool] = [:]) throws -> Draft {
        // One recording may hold the same task done several times.
        let all = demos.count == 1 ? SequenceSkill.repeats(in: demos[0]) ?? demos : demos
        let q = try SequenceSkill.learn(all, narration: narration, decided: decided)
        var s = Skill(name: Explain.suggestName(.sequence(q)), body: .sequence(q), permissions: Permissions(apps: q.apps))
        s.phrases = [s.name]; return Draft(skill: s, universe: [])
    }
    public func chain(_ ids: [UUID], name: String, phrases: [String]) throws -> Skill {
        guard ids.count > 1 else { throw InstinctError.refused("A chain needs at least two skills.") }
        for id in ids { if case .chain = try store.head(id).body { throw InstinctError.refused("A chain cannot contain another chain.") } }
        return try approve(Draft(skill: Skill(name: name, phrases: phrases, body: .chain(ids)), universe: []))
    }

    // MARK: Questions

    private func ask(_ d: inout Draft) {
        d.question = nil; d.column = nil
        switch d.skill.body {
        case .files(let f): d.question = Learner.question(f.rules, d.universe, known: f.examples)
        case .table(let t):
            for c in t.columns { if case .derive(let r) = c.kind, let q = Learner.question(r, d.universe, known: c.examples), q.information > (d.question?.information ?? 0) { d.question = q; d.column = c.name } }
            if let r = t.drop, let q = Learner.question(r, d.universe, known: t.dropExamples), q.information > (d.question?.information ?? 0) { d.question = q; d.column = nil }
        default: break
        }
    }

    public func answer(_ d: inout Draft, _ output: String?) throws {
        guard let q = d.question else { return }
        d.questionsAsked += 1
        switch d.skill.body {
        case .files(var f): f.add(Example(q.record, output, source: .answer), universe: d.universe, model: prior); d.skill.body = .files(f)
        case .table(var t):
            if let c = d.column { try t.correct(column: c, input: q.record, output: output ?? "", model: prior) }
            else { t.dropExamples.append(Example(q.record, output, source: .answer)); t.drop = Learner(model: prior, alwaysCost: 6).learn(t.dropExamples, universe: d.universe) }
            d.skill.body = .table(t)
        default: break
        }
        ask(&d)
    }

    /// Fixes one item of a draft or a saved skill's preview by saying what it should have been.
    public func adjust(_ d: inout Draft, record: Record, output: String?, column: String? = nil) throws {
        d.skill = try corrected(d.skill, record: record, output: output, column: column, universe: d.universe); ask(&d)
    }

    // MARK: Approving and correcting

    @discardableResult
    public func approve(_ d: Draft, name: String? = nil, phrases: [String]? = nil) throws -> Skill {
        try lock.withLock {
            var s = d.skill
            if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty { s.name = name; if phrases == nil { s.phrases = [name] } }
            if let phrases { s.phrases = phrases.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
            s.approved = true
            let saved = try store.commit(s, note: "Taught with \(s.exampleCount) example\(s.exampleCount == 1 ? "" : "s")" + (d.questionsAsked > 0 ? " and \(d.questionsAsked) answer\(d.questionsAsked == 1 ? "" : "s")" : ""))
            for p in saved.phrases + [saved.name] { router.remember(p, saved.id) }
            if let first = d.first {
                switch saved.body {
                case .files(let f): prior = PersonalPrior.update(prior, first: first, truth: f.rules, probes: Array((d.universe + f.examples.map(\.input)).prefix(40)))
                case .table(let t): if let c = t.columns.first(where: { $0.examples.first == first }), case .derive(let r) = c.kind {
                    prior = PersonalPrior.update(prior, first: first, truth: r, probes: Array(d.universe.prefix(40))) }
                default: break
                }
            }
            try persist(); return saved
        }
    }

    private func corrected(_ s: Skill, record: Record, output: String?, column: String?, universe: [Record]) throws -> Skill {
        var s = s
        switch s.body {
        case .files(var f):
            if let output, let why = FileSkill.objection(to: output) { throw InstinctError.refused(why) }
            f.add(Example(record, output, source: .correction), universe: universe, model: prior); s.body = .files(f)
        case .table(var t):
            guard let column else { throw InstinctError.refused("Say which column to correct.") }
            try t.correct(column: column, input: record, output: output ?? "", model: prior); s.body = .table(t)
        default: throw InstinctError.refused("Teach this one again to change it.")
        }
        let lost = SkillStore.unexplained(s)
        guard lost.isEmpty else { throw InstinctError.wouldForget("I cannot find a rule that fits this and everything you showed me before: \(lost.prefix(2).joined(separator: "; ")). If this one is just an exception, skip it this time instead.") }
        return s
    }

    public struct Correction: Sendable {
        public var skill: Skill
        /// Other items whose result changes because of this correction.
        public var alsoChanges: [(before: String?, after: String?)]
    }

    /// Learns from a correction and saves it as a new version, reporting what else it changes.
    public func correct(_ id: UUID, record: Record, output: String?, column: String? = nil, universe: [Record] = []) throws -> Correction {
        try lock.withLock {
            let old = try store.head(id), new = try corrected(old, record: record, output: output, column: column, universe: universe)
            func rules(_ s: Skill) -> RuleSet? {
                switch s.body { case .files(let f): f.rules
                case .table(let t): t.columns.first { $0.name == column }.flatMap { if case .derive(let r) = $0.kind { r } else { nil } }; default: nil } }
            var also: [(String?, String?)] = []
            if let a = rules(old), let b = rules(new) {
                for r in universe where r != record { let x = a.predict(r).output, y = b.predict(r).output; if x != y { also.append((x, y)) } } }
            let saved = try store.commit(new, note: "Corrected: \(output ?? "leave this one alone")")
            var h = health(id); h.log(.init(kind: .corrected, pattern: Health.pattern(record, "needed correcting"))); try store.save(h, "health-\(id.uuidString)")
            return Correction(skill: saved, alsoChanges: also)
        }
    }

    // MARK: Running

    public func finished(_ plan: Plan, _ report: RunReport) {
        lock.withLock {
            habits.log(plan.skill.id)
            var h = health(plan.skill.id)
            for i in plan.items {
                switch i.status {
                case .ready: h.log(.init(kind: .success))
                case .unsure(let w): h.log(.init(kind: .unsure, pattern: Health.pattern(i.record, w)))
                case .blocked(let w): h.log(.init(kind: .failed, pattern: Health.pattern(i.record, w)))
                default: break } }
            for f in report.failures { h.log(.init(kind: .failed, pattern: f)) }
            try? store.save(h, "health-\(plan.skill.id.uuidString)"); try? persist()
        }
    }
    /// Counts a use that has no plan of its own, such as a chain.
    public func logUse(_ id: UUID) { lock.withLock { habits.log(id); try? persist() } }

    /// The plan for a skill on its usual target.
    public func plan(_ s: Skill, windows: WindowSystem? = nil, values: [String: String] = [:]) throws -> Plan {
        switch s.body {
        case .files: return try planner.plan(files: s)
        case .table:
            guard let p = store.load([String: String].self, "last-\(s.id.uuidString)")?["path"] else { throw InstinctError.refused("Use “\(s.name)” on a table once, so it knows which one you mean.") }
            return try planner.plan(table: s, path: p).0
        case .windows: guard let windows else { throw InstinctError.refused("Window control is not available here.") }; return try planner.plan(windows: s, on: windows)
        case .sequence: return try planner.plan(sequence: s, values: values)
        case .chain: throw InstinctError.refused("A chain is planned one skill at a time.")
        }
    }
    /// Lets a table skill work in one more folder, because someone picked a file there.
    public func grantTable(_ id: UUID, folder: URL) throws -> Skill {
        try lock.withLock { var s = try store.head(id); guard case .table = s.body else { throw InstinctError.refused("This is not a table skill.") }
            s.permissions.folders.append(folder.real.path); s.approved = true; return try store.commit(s, note: "Allowed to use \(folder.lastPathComponent)") } }
    public func health(_ id: UUID) -> Health { store.load(Health.self, "health-\(id.uuidString)") ?? Health() }

    /// Which skill a phrase means. Trains the network first if new phrases arrived since last time.
    public func route(_ phrase: String) -> Router.Decision { lock.withLock { router.train(); return router.route(phrase) } }

    /// Remembers what someone meant, or did not mean, by a phrase.
    public func feedback(_ phrase: String, _ skill: UUID, meant: Bool) { lock.withLock { router.remember(phrase, skill, positive: meant); try? persist() } }
    public func remove(_ id: UUID) throws { try lock.withLock { try store.remove(id); router.forget(id); try persist() } }
    public func rename(_ id: UUID, name: String, phrases: [String]) throws -> Skill {
        try lock.withLock { var s = try store.head(id); s.name = name; s.phrases = phrases; let n = try store.commit(s, note: "Renamed")
            router.forget(id); for p in phrases + [name] { router.remember(p, id) }; try persist(); return n } }
    /// Gives an imported skill a place to work and approves it.
    public func grant(_ id: UUID, root: URL) throws -> Skill {
        try lock.withLock { var s = try store.head(id); let p = root.real.path
            if case .files(var f) = s.body { f.root = p; s.body = .files(f) }
            s.permissions.folders = [p]; s.approved = true; let n = try store.commit(s, note: "Allowed to use \(root.lastPathComponent)")
            for x in n.phrases + [n.name] { router.remember(x, id) }; try persist(); return n } }
    public func resetPrior() throws { try lock.withLock { prior = CostModel(); try persist() } }
    private func persist() throws { try store.save(prior, "prior"); try store.save(router, "phrases"); try store.save(habits, "habits") }
}
