import Foundation

/// Exactly what would happen, worked out without touching anything.
public struct Plan: Sendable {
    public enum Status: Hashable, Sendable {
        case ready
        /// Below the confidence gate. Runs only if the user says so.
        case unsure(String)
        /// Policy wants a yes every time.
        case confirm(String)
        /// Will not run.
        case blocked(String)
        /// The skill has nothing to say about this one.
        case leave
    }
    public enum Operation: Codable, Hashable, Sendable {
        case move(from: String, to: String)
        /// `base` is the digest of the file this was worked out from. If it changed since, nothing is written.
        case write(path: String, contents: String, base: String)
        case place(WindowSkill.Slot)
        case ui(UIEvent)
    }
    public struct Item: Identifiable, Sendable {
        public var id: Int
        public var before: String, after: String
        public var operation: Operation?
        public var status: Status
        public var confidence: Double
        public var alternatives: [String] = []
        public var record: Record?
        /// For tables, which column a correction would apply to.
        public var column: String?
        public init(id: Int, before: String, after: String, operation: Operation? = nil, status: Status, confidence: Double, alternatives: [String] = [], record: Record? = nil, column: String? = nil) {
            self.id = id; self.before = before; self.after = after; self.operation = operation; self.status = status; self.confidence = confidence; self.alternatives = alternatives; self.record = record; self.column = column }
    }
    public var skill: Skill
    public var root: String?
    public var items: [Item]
    public var notes: [String] = []
    /// A plan whose items only make sense together (a table, a sequence of steps).
    public var atomic = false

    /// The same plan without some items, for this run only. Nothing is learned from it.
    public func skipping(_ ids: Set<Int>) -> Plan { var p = self; for i in p.items.indices where ids.contains(p.items[i].id) { p.items[i].status = .leave }; return p }
    public var ready: [Item] { items.filter { $0.status == .ready } }
    public var needsAttention: [Item] { items.filter { switch $0.status { case .unsure, .confirm, .blocked: true; default: false } } }
}

public struct Planner: Sendable {
    /// Items below this are held back. Set from measured calibration, see docs/performance.md.
    public var gate = 0.6
    public init(gate: Double = 0.6) { self.gate = gate }

    public func plan(files skill: Skill) throws -> Plan {
        guard case .files(let f) = skill.body else { throw InstinctError.refused("This is not a file skill.") }
        let (files, records) = try f.pending()
        return try plan(skill, f, files, records)
    }

    public func plan(_ skill: Skill, _ f: FileSkill, _ files: [FileEntry], _ records: [Record]) throws -> Plan {
        let fm = FileManager.default, root = URL(fileURLWithPath: f.root).real
        guard skill.permissions.allows(path: root.path) else { throw InstinctError.refused("This skill does not have permission to use \(root.path).") }
        var items: [Plan.Item] = []
        var claimed: [String: Int] = [:]
        for (i, (file, r)) in zip(files, records).enumerated() {
            let p = f.rules.predict(r)
            guard let out = p.output, out != file.path else {
                items.append(.init(id: i, before: file.path, after: file.path, operation: nil, status: .leave, confidence: p.confidence, record: r)); continue
            }
            var status: Plan.Status = p.confidence >= gate ? .ready : .unsure("More than one reading fits what you showed me.")
            if let why = FileSkill.objection(to: out) { status = .blocked(why) }
            else if fm.fileExists(atPath: root.appendingPathComponent(out).path), out.lowercased() != file.path.lowercased() {
                status = .blocked("Something is already there. INSTINCT never overwrites.")
            }
            if case .blocked = status {} else if let other = claimed[out.lowercased()] {
                status = .blocked("Two files would end up with this name.")
                if case .blocked = items[other].status {} else { items[other].status = status }
            } else { claimed[out.lowercased()] = i }
            items.append(.init(id: i, before: file.path, after: out, operation: .move(from: file.path, to: out), status: status, confidence: p.confidence,
                               alternatives: p.alternatives.compactMap(\.output), record: r))
        }
        return Plan(skill: skill, root: root.path, items: items)
    }

    /// `source` is what the rows looked like before a lesson was given in the file itself, so taught rows are not worked on twice.
    public func plan(table skill: Skill, path: String, source: Table? = nil) throws -> (Plan, TableSkill.Result) {
        guard case .table(let t) = skill.body else { throw InstinctError.refused("This is not a table skill.") }
        let url = URL(fileURLWithPath: path).real
        guard skill.permissions.allows(path: url.path) else { throw InstinctError.refused("This skill does not have permission to change \(url.lastPathComponent).") }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { throw InstinctError.unreadable("\(url.lastPathComponent) is not a UTF-8 text table.") }
        let before = try source ?? Table(parsing: text), r = try t.apply(before, gate: gate)
        var items: [Plan.Item] = []
        for (o, cells) in r.cells.enumerated() {
            for (c, cell) in cells.enumerated() where cell.changed || cell.confidence < gate {
                let name = r.table.header[c], old = before.header.firstIndex(of: name).map { before.rows[r.origin[o]][$0] } ?? ""
                items.append(.init(id: items.count, before: "Row \(r.origin[o] + 1), \(name): \(old.isEmpty ? "blank" : old)", after: cell.text,
                                   status: cell.confidence >= gate ? .ready : .unsure("I left this cell as it was."), confidence: cell.confidence,
                                   alternatives: cell.alternatives, record: before.record(r.origin[o]), column: name))
            }
        }
        for d in r.dropped {
            items.append(.init(id: items.count, before: "Row \(d.row + 1): " + before.rows[d.row].prefix(4).joined(separator: ", "), after: "Row removed",
                               status: d.confidence >= gate ? .ready : .confirm("I am not sure this row should go."), confidence: d.confidence, record: before.record(d.row)))
        }
        let out = r.table.text
        var plan = Plan(skill: skill, root: url.deletingLastPathComponent().path, items: items, notes: r.problems, atomic: true)
        if out != text {
            try plan.items.append(.init(id: items.count, before: url.lastPathComponent, after: "Save \(r.table.rows.count) rows, \(r.table.header.count) columns",
                                    operation: .write(path: url.lastPathComponent, contents: out, base: Runner.digest(Data(contentsOf: url))),
                                    status: r.dropped.contains { $0.confidence < gate } ? .confirm("Some removed rows need your yes.") : .ready, confidence: 1))
        }
        return (plan, r)
    }

    public func plan(windows skill: Skill, on system: WindowSystem) throws -> Plan {
        guard case .windows(let w) = skill.body else { throw InstinctError.refused("This is not a window skill.") }
        let open = Dictionary(grouping: try system.windows(), by: \.app)
        let items = w.slots.enumerated().map { i, s -> Plan.Item in
            let mine = open[s.app] ?? [], have = mine.indices.contains(s.index) ? mine[s.index] : nil
            var status: Plan.Status = .ready
            if !skill.permissions.apps.contains(s.app) { status = .blocked("This skill may not move \(s.appName) windows.") }
            else if have == nil { status = .blocked("\(s.appName) has no open window.") }
            else if have!.frame.distance(s.frame) < 0.01 { status = .leave }
            return .init(id: i, before: "\(s.appName), \(have?.frame.spoken ?? "not open")", after: s.frame.spoken, operation: .place(s), status: status, confidence: 1)
        }
        return Plan(skill: skill, items: items)
    }

    public func plan(sequence skill: Skill, values: [String: String]) throws -> Plan {
        guard case .sequence(let s) = skill.body else { throw InstinctError.refused("This is not a steps skill.") }
        let items = s.steps.enumerated().map { i, step -> Plan.Item in
            var action = step.action, status: Plan.Status = .ready, label: String
            let (text, conf) = s.text(for: step, values)
            switch step.action {
            case .press(let e): label = "Press \(e.spoken)"
            case .key(let k): label = "Press \(k)"
            case .activate: label = "Switch to the app"
            case .enter(let e, _):
                label = "Type “\(text ?? "?")” into \(e.spoken)"
                if let text { action = .enter(e, text) } else { status = .blocked("I need a value here.") }
            }
            if !skill.permissions.apps.contains(step.app) { status = .blocked("This skill may not use \(step.app).") }
            switch Policy.judge(action, app: step.app) {
            case .allowed: break
            case .confirm(let why): if status == .ready { status = .confirm(why) }
            case .forbidden(let why): status = .blocked(why)
            }
            if status == .ready, conf < gate { status = .unsure("I am not sure what to type.") }
            if status == .ready, step.support < 1 { status = .unsure("You only did this some of the time.") }
            return .init(id: i, before: "Step \(i + 1)", after: label, operation: .ui(UIEvent(app: step.app, action: action)), status: status, confidence: conf * step.support)
        }
        return Plan(skill: skill, items: items, atomic: true)
    }
}
