import SwiftUI
import Observation
import UniformTypeIdentifiers
import InstinctCore
import InstinctMac

@MainActor @Observable final class AppModel {
    enum Screen { case home, skill(UUID), lesson(Lesson), activity, settings }
    let studio: Studio
    var screen = Screen.home
    var skills: [Skill] = []
    var search = ""
    var error: String?
    var runs: [RunReport] = []
    var likely: [UUID] = []
    var chains: [[UUID]] = []
    var watching: Watch?
    var provider = ProviderSettings()
    var openMain: () -> Void = {}
    var openHUD: () -> Void = {}
    var closeHUD: () -> Void = {}

    init(home: URL = SkillStore.defaultHome) throws {
        studio = try Studio(home: home); provider = studio.store.load(ProviderSettings.self, "provider") ?? ProviderSettings(); reload()
        let cut = studio.runner.interrupted()
        if let c = cut.first { error = "“\(c.name)” was cut short last time after \(c.done) change\(c.done == 1 ? "" : "s"). You can undo it in Activity." } }

    func reload() {
        skills = studio.store.all().sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }; runs = studio.runner.history()
        // Three uses is the least that can be called a habit.
        let uses = Dictionary(grouping: studio.habits.uses, by: \.skill); likely = studio.habits.likely().filter { $0.1 > 0.35 && (uses[$0.0]?.count ?? 0) >= 3 }.map(\.0); let known = Set(skills.map(\.id))
        let have = Set(skills.compactMap { if case .chain(let c) = $0.body { c } else { nil } })
        chains = studio.habits.chains().filter { $0.allSatisfy(known.contains) && !have.contains($0) } }
    var shown: [Skill] { let q = search.trimmingCharacters(in: .whitespaces); return q.isEmpty ? skills : skills.filter { s in s.name.localizedCaseInsensitiveContains(q) || s.phrases.contains { $0.localizedCaseInsensitiveContains(q) } || Explain.skill(s).contains { $0.localizedCaseInsensitiveContains(q) } } }
    /// How far apart a skill's threads hang: its record once it has one, and before that how torn it was between rules.
    func doubt(_ s: Skill) -> Double { let e = studio.health(s.id).events, right = e.filter { $0.kind == .success }.count, wrong = e.filter { $0.kind == .corrected }.count
        return right + wrong == 0 ? min(0.45, 1 - s.certainty) : 1 - Double(right + 1) / Double(right + wrong + 2) }
    func go(_ s: Screen) { withAnimation(.smooth(duration: 0.45)) { screen = s } }
    func attempt(_ f: () throws -> Void) { do { try f() } catch { self.error = error.localizedDescription } }
    private func lesson(_ s: Lesson.Subject) -> Lesson { let l = Lesson(studio: studio, subject: s); l.finished = { [weak self] _ in self?.reload() }; return l }

    // MARK: Starting a lesson

    func practise() { attempt {
        let u = try Practice.folder(in: studio.store.home); try Practice.write(Practice.documents, to: u)
        let l = lesson(.files(u)); l.practice = true; try l.loadFiles(u); go(.lesson(l)); openMain() } }
    func practiseTable() { attempt {
        let u = try Practice.folder(in: studio.store.home).appendingPathComponent("hours.csv"); try Practice.table.write(to: u, atomically: true, encoding: .utf8)
        let l = lesson(.table(u)); l.practice = true; try l.loadTable(u); go(.lesson(l)); openMain() } }
    func pick(folders: Bool, prompt: String) -> URL? {
        let p = NSOpenPanel(); p.canChooseDirectories = folders; p.canChooseFiles = !folders; p.prompt = prompt; if !folders { p.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText] }
        return p.runModal() == .OK ? p.url : nil }
    func teachHere(_ u: URL) { attempt {
        var dir: ObjCBool = false; FileManager.default.fileExists(atPath: u.path, isDirectory: &dir)
        let l = lesson(dir.boolValue ? .files(u) : .table(u)); if dir.boolValue { try l.loadFiles(u) } else { try l.loadTable(u) }; go(.lesson(l)); openMain() } }

    /// Watches one folder, one table, the windows, or clicks in apps, from now until Finish.
    func watch(_ k: Watch.Kind) { attempt {
        let w = Watch(k); try w.start(); watching = w; openHUD() } }
    func finishWatching() {
        guard let w = watching else { return }
        attempt {
            switch w.kind {
            case .folder(let u):
                let d = try studio.teachFiles(root: u, before: w.before, narration: w.narration), l = lesson(.files(u)); l.base = d.skill; l.files = d.files; l.records = d.universe; l.notes = d.notes; l.narration = w.narration; l.refresh(); show(l)
            case .table(let u):
                let d = try studio.teachTable(path: u, before: w.table!, narration: w.narration), l = lesson(.table(u))
                // The file already holds the taught rows; put the lesson on the original so nothing is applied twice.
                l.base = d.skill; l.table = w.table; l.original = w.table; l.refresh(); show(l)
            case .windows: let d = try studio.teachWindows(before: w.windows, after: try MacWindows().windows()), l = lesson(.other); l.base = d.skill; l.refresh(); show(l)
            case .steps: let d = try studio.teachSequence([w.stopSteps()], narration: w.narration), l = lesson(.other); l.base = d.skill; l.refresh(); show(l)
            }
        }
        w.stop(); watching = nil; closeHUD(); openMain() }
    func discardWatching() { watching?.stop(); watching = nil; closeHUD() }
    private func show(_ l: Lesson) { go(.lesson(l)) }

    // MARK: Using a skill

    func open(_ s: Skill) { attempt {
        guard s.approved else { return go(.skill(s.id)) }
        switch s.body {
        case .files(let f):
            guard FileManager.default.fileExists(atPath: f.root) else { throw InstinctError.notFound("The folder this skill works in is gone: \(f.root)") }
            let l = lesson(.files(URL(fileURLWithPath: f.root))); l.saved = s; l.practice = f.root.contains("/Practice/"); (l.files, l.records) = try f.pending(); l.refresh(); show(l)
        case .table:
            let last = studio.store.load([String: String].self, "last-\(s.id.uuidString)")?["path"].map { URL(fileURLWithPath: $0) }
            guard let u = last.flatMap({ FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }) ?? pick(folders: false, prompt: "Use this table") else { return }
            try openTable(s, u)
        case .chain: go(.skill(s.id))
        default: let l = lesson(.other); l.saved = s; if case .sequence(let q) = s.body { for i in q.inputs { l.values[i] = "" } }; l.refresh(); show(l) }
        openMain() } }
    /// Choosing a file in the open panel is the permission to change that one folder.
    func openTable(_ s: Skill, _ u: URL) throws {
        var s = s; if !s.permissions.allows(path: u.real.path) { s = try studio.grantTable(s.id, folder: u.deletingLastPathComponent()); reload() }
        try studio.store.save(["path": u.path], "last-\(s.id.uuidString)"); let l = lesson(.table(u)); l.saved = s; try l.loadTable(u); l.refresh(); show(l) }

    /// Runs each skill in a chain, stopping at the first thing that needs a person.
    func runChain(_ s: Skill, done: @escaping (String) -> Void) {
        guard case .chain(let ids) = s.body else { return }; let studio = studio; studio.runner.stopSwitch.reset()
        Lesson.queue.async {
            var said: [String] = []
            do { for id in ids {
                let k = try studio.store.head(id), p = try studio.plan(k, windows: MacWindows(only: k.permissions.apps))
                let r = try studio.runner.run(p, windows: MacWindows(only: p.skill.permissions.apps), ui: MacDriver()); studio.finished(p, r)
                said.append("\(k.name): \(r.done) done" + (p.needsAttention.isEmpty ? "" : ", \(p.needsAttention.count) held back")); if r.outcome != .completed { break } }
                studio.logUse(s.id)
            } catch { said.append(error.localizedDescription) }
            DispatchQueue.main.async { self.reload(); done(said.joined(separator: ". ") + ".") } } }
    func stopEverything() { studio.runner.stopSwitch.stop(); discardWatching() }
    func exportSkill(_ s: Skill, examples: Bool) { attempt {
        let d = try studio.store.export(s.id, includingExamples: examples), p = NSSavePanel(); p.nameFieldStringValue = s.name.replacingOccurrences(of: "/", with: "-") + ".instinct"
        if p.runModal() == .OK, let u = p.url { try d.write(to: u, options: .atomic) } } }
    func importSkill() { let p = NSOpenPanel(); p.prompt = "Import"; guard p.runModal() == .OK, let u = p.url else { return }
        attempt { let s = try studio.store.importSkill(Data(contentsOf: u)); reload(); go(.skill(s.id)) } }
    func saveProvider() { try? studio.store.save(provider, "provider") }
}

/// A bounded recording. It sees one folder, one file, window frames, or clicks, and only until it is finished.
@MainActor @Observable final class Watch {
    enum Kind { case folder(URL), table(URL), windows, steps }
    struct Seen: Identifiable, Equatable { let id: String; var before: String, after: String }
    let kind: Kind
    var narration = ""
    var seen: [Seen] = []
    @ObservationIgnored var before: [FileEntry] = []
    @ObservationIgnored var table: Sheet?
    @ObservationIgnored var windows: [WindowState] = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var steps: StepRecorder?
    @ObservationIgnored private var stopped = false
    init(_ k: Kind) { kind = k }
    var title: String { switch kind { case .folder(let u): u.lastPathComponent; case .table(let u): u.lastPathComponent; case .windows: "Your windows"; case .steps: "Your clicks" } }
    var hint: String { switch kind {
        case .folder: "Rename or move one file the way you like it, in Finder."
        case .table: "Change the table in any app and save it."
        case .windows: "Put your windows where you want them."
        case .steps: "Do the task once. Passwords and single keystrokes are never recorded." } }
    func start() throws {
        switch kind {
        case .folder(let u): before = try FileScanner(u).scan()
        case .table(let u): table = try Sheet(parsing: String(contentsOf: u, encoding: .utf8))
        case .windows: if !Access.accessibility { Access.askForAccessibility() }; windows = try MacWindows().windows()
        case .steps: if !Access.accessibility { Access.askForAccessibility() }; let s = StepRecorder(); try s.start(); steps = s
            s.onEvent = { [weak self] e in MainActor.assumeIsolated { guard let self else { return }; self.seen.append(.init(id: "\(self.seen.count)", before: "", after: Watch.say(e))) } } }
        if case .steps = kind { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } } }
    static func say(_ e: UIEvent) -> String { switch e.action { case .press(let p): "Press \(p.spoken)"; case .enter(let p, let t): "Type “\(t)” into \(p.spoken)"; case .key(let k): "Press \(k)"; case .activate(let a): "Switch to \(NSRunningApplication.runningApplications(withBundleIdentifier: a).first?.localizedName ?? a)" } }
    private func look() {
        var now: [Seen] = []
        switch kind {
        case .folder(let u):
            guard let a = try? FileScanner(u).scan() else { return }; let was = Dictionary(before.map { ($0.inode, $0.path) }, uniquingKeysWith: { a, _ in a })
            now = a.compactMap { f in was[f.inode].flatMap { $0 != f.path ? Seen(id: "\(f.inode)", before: $0, after: f.path) : nil } }
        case .table(let u): guard let t = try? Sheet(parsing: String(contentsOf: u, encoding: .utf8)), let b = table, t != b else { break }
            let cells = zip(b.rows, t.rows).reduce(0) { $0 + zip($1.0, $1.1).filter { $0 != $1 }.count }, extra = t.header.filter { !b.header.contains($0) }
            now = [Seen(id: "t", before: "\(b.rows.count) rows, \(b.header.count) columns", after: extra.isEmpty ? "\(cells) cells differ" : "New column \(extra.joined(separator: ", "))")]
        case .windows: guard let w = try? MacWindows().windows() else { break }
            now = w.compactMap { x in windows.first { $0.app == x.app && $0.title == x.title }.flatMap { $0.frame.distance(x.frame) > 0.02 ? Seen(id: x.app + x.title, before: x.appName, after: x.frame.spoken) : nil } }
        case .steps: return }
        if now != seen { withAnimation(.snappy) { seen = now } } }
    func stopSteps() -> [UIEvent] { stopped = true; return steps?.stop() ?? [] }
    func stop() { timer?.invalidate(); timer = nil; if !stopped { _ = steps?.stop() }; steps = nil }
}
