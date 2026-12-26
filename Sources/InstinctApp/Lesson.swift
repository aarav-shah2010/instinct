import SwiftUI
import Observation
import InstinctCore
import InstinctMac

/// SwiftUI has a `Table` of its own.
typealias Sheet = InstinctCore.Table

/// One sheet of work: things on the left, what each should become on the right.
/// Teaching, previewing and correcting are the same view of the same object.
@MainActor @Observable final class Lesson: Identifiable {
    enum Subject { case files(URL), table(URL?), other }
    enum Phase: Equatable { case open, running(Int, Int), done(RunReport) }
    let id = UUID(), studio: Studio, subject: Subject
    /// The saved skill this sheet belongs to. Nil while it is still being taught.
    var saved: Skill?
    /// What was learned from watching, before anything was typed here.
    var base: Skill?
    var draft: Studio.Draft?
    var plan: Plan?
    var phase = Phase.open
    var name = ""
    var named = false
    var narration = "" { didSet { if narration != oldValue { refresh() } } }
    var notes: [String] = []
    var message: String?
    var lost: [String] = []
    var accepted: Set<Int> = []
    /// Left out of this run only.
    var skipped: Set<Int> = []
    var busy = false
    var practice = false
    var practiceBatch = 0

    // Files
    var files: [FileEntry] = []
    var records: [Record] = []
    var edits: [Int: String?] = [:]
    var answered: Set<Int> = []
    var editing: Int?
    var typed = ""
    // Tables
    var table: Sheet?
    var original: Sheet?
    var result: TableSkill.Result?
    var newColumns: [String] = []
    var cells: [String: [Int: String]] = [:]
    var cellAnswers = 0
    // Steps
    var values: [String: String] = [:] { didSet { if values != oldValue { refresh() } } }

    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var working = false
    @ObservationIgnored private var again = false
    @ObservationIgnored static let queue = DispatchQueue(label: "instinct.lesson", qos: .userInitiated)
    @ObservationIgnored var finished: ((Lesson) -> Void)?

    @ObservationIgnored private var settled: [() -> Void] = []
    @ObservationIgnored private var ended: ((RunReport?) -> Void)?
    /// Runs `f` once everything typed so far has been learned.
    func whenSettled(_ f: @escaping () -> Void) { if working { settled.append(f) } else { f() } }
    /// Runs `f` with the report when the next run ends, or nil if it could not.
    func whenDone(_ f: @escaping (RunReport?) -> Void) { ended = f }

    init(studio: Studio, subject: Subject) { self.studio = studio; self.subject = subject }

    var skill: Skill? { draft?.skill ?? saved ?? base }
    var isTeaching: Bool { saved == nil }
    /// Decided once, when the lesson opens: teaching by naming a file uses the loom.
    @ObservationIgnored lazy var onLoom: Bool = { if case .files = subject { saved == nil && base == nil && !files.isEmpty } else { false } }()
    var question: Question? { phase == .open ? draft?.question : nil }
    var questionColumn: String? { draft?.column }

    /// What the light shows. Averages the doubt of what is actually on the sheet, so it falls as rows resolve.
    var light: Light {
        let live = plan?.items.filter { $0.status != .leave && $0.operation != nil || $0.column != nil } ?? []
        var doubt = 1.0
        if skill != nil { doubt = live.isEmpty ? (skill.map { 1 - $0.certainty } ?? 1) : live.map { 1 - $0.confidence }.reduce(0, +) / Double(live.count) }
        if question != nil { doubt = max(doubt, 0.28) }
        var e = 0.2; if case .running = phase { e = 1 }; if case .done = phase { doubt = 0; e = 0.4 }
        return Light(doubt: min(0.8, doubt * 1.35), pins: min(8, (skill?.exampleCount ?? 0)), energy: e, seed: Double(abs((saved?.id ?? id).uuidString.hashValueStable % 997)) / 40, height: 0.22, centre: 0.38)
    }
    var readyCount: Int { guard let plan else { return 0 }; return plan.items.filter { $0.operation != nil && !skipped.contains($0.id) && ($0.status == .ready || accepted.contains($0.id)) }.count }
    var heldCount: Int { plan?.needsAttention.filter { !accepted.contains($0.id) && !skipped.contains($0.id) }.count ?? 0 }
    var cellCount: Int { plan?.items.filter { $0.operation == nil && $0.status == .ready }.count ?? 0 }

    func accept(_ id: Int, _ on: Bool) { if on { accepted.insert(id) } else { accepted.remove(id) } }

    // MARK: Loading

    func loadFiles(_ root: URL) throws {
        let s = FileScanner(root); files = try s.scan().filter { $0.folder.isEmpty }; records = s.records(files, contents: true)
        if files.isEmpty { throw InstinctError.nothingLearned("There are no files directly inside \(root.lastPathComponent).") } }
    func loadTable(_ url: URL) throws {
        guard let t = try? String(contentsOf: url, encoding: .utf8) else { throw InstinctError.unreadable("\(url.lastPathComponent) is not a comma- or tab-separated text table.") }
        table = try Sheet(parsing: t) }

    // MARK: Learning

    /// Relearns from everything on the sheet. Safe to call on every keystroke: only the newest state is ever computed.
    func refresh() {
        guard phase == .open else { return }
        if working { again = true; return }
        generation += 1; working = true
        let studio = studio, saved = saved, base = base, files = files, records = records, edits = edits, answered = answered, narration = narration, table = table, cols = newColumns.filter { !$0.isEmpty }, cells = cells, n = cellAnswers, values = values, original = original
        let subject = subject
        Self.queue.async {
            var out: Result<(Studio.Draft?, Plan?, TableSkill.Result?), Error>
            do {
                switch subject {
                case .files(let root):
                    let d: Studio.Draft? = saved == nil ? (edits.isEmpty && base == nil ? nil : try studio.draftFiles(root: root, base: base, files: files, records: records, edits: edits, answered: answered, narration: narration)) : nil
                    guard let s = d?.skill ?? saved, case .files(let f) = s.body else { out = .success((nil, nil, nil)); break }
                    out = .success((d, try studio.planner.plan(s, f, files, records), nil))
                case .table(let url):
                    let d: Studio.Draft? = saved == nil && base == nil ? (cells.values.allSatisfy(\.isEmpty) ? nil : try studio.draftTable(table!, newColumns: cols, edits: cells, path: url, answered: n, narration: narration)) : nil
                    guard let s = d?.skill ?? saved ?? base, case .table(let t) = s.body else { out = .success((nil, nil, nil)); break }
                    if let url, table != nil { let (p, r) = try studio.planner.plan(table: s, path: url.path, source: original); out = .success((d, p, r)) }
                    else { out = .success((d, nil, try t.apply(table!))) }
                case .other:
                    guard let s = saved ?? base else { out = .success((nil, nil, nil)); break }
                    switch s.body {
                    case .windows: out = .success((nil, try studio.planner.plan(windows: s, on: MacWindows(only: s.permissions.apps)), nil))
                    case .sequence: out = .success((nil, try studio.planner.plan(sequence: s, values: values), nil))
                    default: out = .success((nil, nil, nil)) }
                }
            } catch { out = .failure(error) }
            DispatchQueue.main.async { self.landed(out) }
        }
    }
    private func landed(_ out: Result<(Studio.Draft?, Plan?, TableSkill.Result?), Error>) {
        working = false
        if again { again = false; refresh(); return }
        guard phase == .open else { return }
        switch out {
        case .success(let (d, p, r)):
            draft = d; plan = p; result = r; message = nil
            if let s = skill, !named { name = s.name }
            lost = d.map { SkillStore.unexplained($0.skill) } ?? []
        case .failure(let e): message = e.localizedDescription }
        defer { let s = settled; settled = []; s.forEach { $0() } }
        accepted = accepted.filter { i in plan?.items.first { $0.id == i }.map { if case .leave = $0.status { false } else { true } } ?? false }
    }

    // MARK: Showing and correcting

    /// Live while typing. Nothing is saved and nothing on disk changes.
    func type(_ row: Int, _ text: String?) { guard isTeaching else { return }; edits[row] = .some(text.map { complete($0, row) }); refresh() }
    /// People leave the extension off, as Finder lets them. Losing it would break the file, so it is put back.
    func complete(_ t: String, _ row: Int) -> String {
        let ext = (files[row].name as NSString).pathExtension; guard !ext.isEmpty, !t.hasSuffix("/") else { return t }
        for n in stride(from: ext.count + 1, through: 1, by: -1) { let part = String("." + ext).prefix(n); if t.lowercased().hasSuffix(part.lowercased()) { return String(t.dropLast(n)) + "." + ext } }
        return t + "." + ext }
    func unpin(_ row: Int) { edits[row] = nil; answered.remove(row); if edits.isEmpty && base == nil { draft = nil; plan = nil }; refresh() }
    func answer(_ output: String?) {
        guard let q = question else { return }
        if case .table = subject { if let c = draft?.column { cells[c, default: [:]][q.index] = output ?? ""; cellAnswers += 1 } }
        else if let i = records.firstIndex(of: q.record) { edits[i] = .some(output); answered.insert(i) }
        refresh() }

    /// On a saved skill, changing one result is a correction: it is learned for good, as a new version.
    func correct(_ item: Plan.Item, to output: String?) {
        guard let saved, let r = item.record else { return }
        do {
            let c = try studio.correct(saved.id, record: r, output: output, column: item.column, universe: table?.records ?? records)
            self.saved = c.skill
            let n = c.alsoChanges.count
            refresh(); notes = [n == 0 ? "Learned. Saved as version \(c.skill.version)." : "Learned. This also changes \(n) other\(n == 1 ? "" : "s"). Saved as version \(c.skill.version)."]
        } catch { message = error.localizedDescription }
    }

    // MARK: Approving and running

    func save() -> Skill? {
        if let saved { return saved }
        do {
            let n = name.trimmingCharacters(in: .whitespaces)
            var s: Skill
            if let d = draft { s = try studio.approve(d, name: n) } else if let b = base { s = try studio.approve(Studio.Draft(skill: b, universe: records), name: n) } else { return nil }
            if case .table(let u?) = subject { try studio.store.save(["path": u.path], "last-\(s.id.uuidString)"); s = try studio.store.head(s.id) }
            saved = s; draft = nil; finished?(self); return s
        } catch { message = error.localizedDescription; return nil }
    }
    func run() {
        editing = nil; guard phase == .open, let s = save() else { return }
        let studio = studio, subject = subject, files = files, records = records, accepted = accepted, values = values, original = original, skipped = skipped
        studio.runner.stopSwitch.reset(); phase = .running(0, max(1, readyCount))
        Self.queue.async {
            do {
                // Worked out again from the approved skill and the disk as it is now, then run.
                var p: Plan
                switch s.body {
                case .files(let f): p = try studio.planner.plan(s, f, files, records)
                case .table: guard case .table(let u?) = subject else { throw InstinctError.refused("Choose a table first.") }; p = try studio.planner.plan(table: s, path: u.path, source: original).0
                case .windows: p = try studio.planner.plan(windows: s, on: MacWindows(only: s.permissions.apps))
                case .sequence: p = try studio.planner.plan(sequence: s, values: values)
                case .chain: throw InstinctError.refused("Run chains from their own page.") }
                p = p.skipping(skipped); let ran = p, started = Date()
                let r = try studio.runner.run(ran, accepting: accepted, windows: MacWindows(only: s.permissions.apps), ui: MacDriver()) { a, b in
                    DispatchQueue.main.async { if case .running = self.phase { withAnimation(.linear(duration: 0.08)) { self.phase = .running(a, b) } } } }
                studio.finished(ran, r)
                // Long enough to see that something happened, never longer.
                Thread.sleep(forTimeInterval: max(0, 0.7 - Date().timeIntervalSince(started)))
                DispatchQueue.main.async { withAnimation(.smooth(duration: 0.5)) { self.plan = ran; self.phase = .done(r) }; self.finished?(self); let e = self.ended; self.ended = nil; e?(r) }
            } catch { DispatchQueue.main.async { self.phase = .open; self.message = error.localizedDescription; let e = self.ended; self.ended = nil; e?(nil) } }
        }
    }
    func undo() {
        guard case .done(let r) = phase else { return }
        do { let p = try studio.runner.undo(r.id, windows: MacWindows()); withAnimation(.smooth) { phase = .open }; reload(); notes = [p.isEmpty ? "Everything is back where it was." : p.joined(separator: " ")]; finished?(self) } catch { message = error.localizedDescription }
    }
    /// Looks at the disk again.
    func reload() {
        phase = .open; accepted = []; skipped = []; message = nil
        do {
            switch subject {
            case .files: if case .files(let f)? = saved?.body { (files, records) = try f.pending(); edits = [:]; answered = [] }
            case .table(let u?): original = nil; try loadTable(u)
            default: break }
        } catch { message = error.localizedDescription }
        refresh()
    }
    /// Practice only: a second batch of documents the skill has never seen.
    func deliverMore() {
        guard case .files(let u) = subject else { return }
        try? Practice.write(Practice.later, to: u); practiceBatch = 1; withAnimation(.smooth) { reload() }; notes = ["Five new documents arrived. These are the first ones this skill has never seen."]
    }
}
