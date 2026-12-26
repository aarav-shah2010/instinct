import Foundation
import CryptoKit

/// Set from anywhere, checked before every single action.
public final class StopSwitch: @unchecked Sendable {
    private let lock = NSLock(); private var on = false
    public init() {}
    public func stop() { lock.withLock { on = true } }
    public func reset() { lock.withLock { on = false } }
    public var isStopped: Bool { lock.withLock { on } }
}

/// One line of a run's journal. The intent is on disk before the action happens, so a crash can always be explained.
struct JournalLine: Codable {
    enum Kind: String, Codable { case begin, intent, done, failed, end, undone }
    var kind: Kind
    var at = Date()
    var index: Int?, operation: Plan.Operation?
    var skill: UUID?, name: String?, version: Int?, root: String?
    var inode: UInt64?, digest: String?, backup: String?, message: String?
    var createdFolders: [String]?
    var previous: UnitRect?
}

public struct RunReport: Codable, Hashable, Sendable, Identifiable {
    public enum Outcome: String, Codable, Sendable { case completed, stopped, failed, interrupted }
    public var id: String
    public var skill: UUID, name: String, version: Int
    public var date: Date
    public var done: Int, failures: [String]
    public var outcome: Outcome
    public var seconds: Double
    public var undone: Bool
    public var canUndo: Bool
    public var changes: [String]
}

/// Carries out plans, writing down each action before and after it happens.
public final class Runner: @unchecked Sendable {
    public let runs: URL
    public let stopSwitch: StopSwitch
    public init(home: URL, stop: StopSwitch = StopSwitch()) throws {
        runs = home.appendingPathComponent("runs"); stopSwitch = stop
        try FileManager.default.createDirectory(at: runs, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private final class Journal {
        let handle: FileHandle
        init(_ url: URL) throws {
            if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
            handle = try FileHandle(forWritingTo: url); try handle.seekToEnd()
        }
        func write(_ l: JournalLine) throws {
            var d = try JSONEncoder.instinct.encode(l); d.append(10)
            try handle.write(contentsOf: d); try handle.synchronize()
        }
        deinit { try? handle.close() }
    }

    static func digest(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    /// Runs the ready items, plus any the user explicitly accepted. Blocked items never run.
    public func run(_ plan: Plan, accepting: Set<Int> = [], windows: WindowSystem? = nil, ui: UIDriver? = nil,
                    progress: ((Int, Int) -> Void)? = nil) throws -> RunReport {
        guard plan.skill.approved else { throw InstinctError.refused("Approve this skill before running it.") }
        let chosen = plan.items.filter { item in
            guard item.operation != nil else { return false }
            switch item.status { case .ready: return true; case .unsure, .confirm: return accepting.contains(item.id); case .blocked, .leave: return false }
        }
        if plan.atomic, let hold = plan.items.first(where: { item in
            guard item.operation != nil else { return false }
            switch item.status { case .blocked: return true; case .unsure, .confirm: return !accepting.contains(item.id); default: return false } }) {
            throw InstinctError.refused("Not started: “\(hold.after)” needs your attention first.")
        }
        let id = Self.stamp() + "-" + UUID().uuidString.prefix(4), dir = runs.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let j = try Journal(dir.appendingPathComponent("journal.jsonl")), start = Date()
        try j.write(JournalLine(kind: .begin, skill: plan.skill.id, name: plan.skill.name, version: plan.skill.version, root: plan.root))
        var failures = 0, stopped = false
        for (n, item) in chosen.enumerated() {
            if stopSwitch.isStopped { stopped = true; break }
            var line = JournalLine(kind: .intent, index: item.id, operation: item.operation)
            try prepare(&line, item.operation!, plan, dir)
            try j.write(line)
            do {
                line.kind = .done
                try perform(item.operation!, plan, &line, windows, ui)
                try j.write(line)
            } catch {
                line.kind = .failed; line.message = error.localizedDescription
                try j.write(line); failures += 1
                if plan.atomic { break }
            }
            progress?(n + 1, chosen.count)
        }
        try j.write(JournalLine(kind: .end, message: stopped ? "stopped" : failures > 0 && plan.atomic ? "failed" : "completed"))
        var r = try report(id); r.seconds = Date().timeIntervalSince(start); return r
    }

    private func prepare(_ line: inout JournalLine, _ op: Plan.Operation, _ plan: Plan, _ dir: URL) throws {
        guard case .write(let path, _, _) = op, let root = plan.root else { return }
        let u = URL(fileURLWithPath: root).appendingPathComponent(path)
        let backup = dir.appendingPathComponent("before-\(line.index ?? 0)")
        try FileManager.default.copyItem(at: u, to: backup); line.backup = backup.lastPathComponent
    }

    private func perform(_ op: Plan.Operation, _ plan: Plan, _ line: inout JournalLine, _ windows: WindowSystem?, _ ui: UIDriver?) throws {
        switch op {
        case .move(let from, let to):
            guard let root = plan.root, plan.skill.permissions.allows(path: root) else { throw InstinctError.refused("No permission for this folder.") }
            if let why = FileSkill.objection(to: to) { throw InstinctError.refused(why) }
            let (inode, made) = try Self.move(root: root, from: from, to: to)
            line.inode = inode; line.createdFolders = made
        case .write(let path, let contents, let base):
            guard let root = plan.root else { throw InstinctError.refused("No folder.") }
            let u = URL(fileURLWithPath: root).appendingPathComponent(path)
            guard plan.skill.permissions.allows(path: u.path) else { throw InstinctError.refused("No permission for this file.") }
            guard Self.digest(try Data(contentsOf: u)) == base else { throw InstinctError.refused("\(path) changed after the preview. Look at the preview again.") }
            let d = Data(contents.utf8)
            try d.write(to: u, options: .atomic); line.digest = Self.digest(d)
        case .place(let slot):
            guard let windows else { throw InstinctError.refused("Window control is not available.") }
            guard plan.skill.permissions.apps.contains(slot.app) else { throw InstinctError.refused("No permission for \(slot.appName).") }
            let mine = try windows.windows().filter { $0.app == slot.app }
            guard mine.indices.contains(slot.index) else { throw InstinctError.notFound("\(slot.appName) has no open window.") }
            line.previous = mine[slot.index].frame
            let got = try windows.place(app: slot.app, index: slot.index, frame: slot.frame, display: slot.display)
            // Some apps refuse small sizes. Say so instead of claiming success.
            if got.distance(slot.frame) > 0.06 { throw InstinctError.refused("\(slot.appName) would not take that size.") }
        case .ui(let e):
            guard let ui else { throw InstinctError.refused("App control is not available.") }
            try Self.act(e, ui, permitted: plan.skill.permissions.apps)
        }
    }

    /// One interface action: find the element, make sure there is only one candidate, act, check.
    static func act(_ e: UIEvent, _ ui: UIDriver, permitted: [String]) throws {
        guard permitted.contains(e.app) else { throw InstinctError.refused("No permission for \(e.app).") }
        guard let want = e.action.target else { try ui.perform(e.action, on: nil, app: e.app); return }
        guard let m = ElementResolver().resolve(want, in: try ui.elements(app: e.app)), m.score >= 0.62 else {
            throw InstinctError.notFound("I could not find \(want.spoken). The app may have changed.") }
        guard m.margin >= 0.04 || m.exact else { throw InstinctError.notFound("There is more than one \(want.spoken), and I cannot tell which.") }
        guard m.node.isEnabled else { throw InstinctError.refused("\(want.spoken) is switched off right now.") }
        // Judge what is really on screen, not what was remembered.
        var live = e.action
        switch e.action { case .press: live = .press(m.node.print); case .enter(_, let t): live = .enter(m.node.print, t); default: break }
        if case .forbidden(let why) = Policy.judge(live, app: e.app, secure: m.node.isSecure) { throw InstinctError.refused(why) }
        if case .confirm(let why) = Policy.judge(live, app: e.app), case .allowed = Policy.judge(e.action, app: e.app) {
            throw InstinctError.refused("The button changed since you taught me. " + why) }
        try ui.perform(live, on: m.node, app: e.app)
        if case .enter(_, let t) = live, let now = ui.value(of: m.node, app: e.app), now != t {
            throw InstinctError.refused("I typed into \(want.spoken) but it now says “\(now)”.") }
    }

    /// Renames without ever replacing anything, even if another program creates the destination at the same moment.
    static func move(root: String, from: String, to: String) throws -> (UInt64, [String]) {
        let fm = FileManager.default, base = URL(fileURLWithPath: root).real
        let src = base.appendingPathComponent(from), dst = base.appendingPathComponent(to), parent = dst.deletingLastPathComponent()
        var made: [String] = [], probe = parent
        while !fm.fileExists(atPath: probe.path) { made.append(String(probe.path.dropFirst(base.path.count + 1))); probe.deleteLastPathComponent() }
        // A symlink inside the folder must not lead outside it.
        let real = probe.real.path
        guard real == base.path || real.hasPrefix(base.path + "/") else { throw InstinctError.refused("The destination is outside the folder.") }
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        var st = stat()
        guard lstat(src.path, &st) == 0 else { throw InstinctError.notFound("\(from) is no longer there.") }
        if renamex_np(src.path, dst.path, UInt32(RENAME_EXCL)) != 0 {
            let e = errno
            var d = stat()
            if e == EEXIST, lstat(dst.path, &d) == 0, d.st_ino == st.st_ino {   // only the letter case changes
                guard rename(src.path, dst.path) == 0 else { throw InstinctError.refused(String(cString: strerror(errno))) }
            } else { throw InstinctError.refused(e == EEXIST ? "Something is already at \(to)." : String(cString: strerror(e))) }
        }
        return (st.st_ino, made)
    }

    // MARK: History and undo

    private static func stamp() -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss-SSS"; return f.string(from: Date()) }

    private func lines(_ id: String) throws -> [JournalLine] {
        let d = try Data(contentsOf: runs.appendingPathComponent(id).appendingPathComponent("journal.jsonl"))
        // A crash can leave a torn last line. Everything before it is still good.
        return d.split(separator: 10).compactMap { try? JSONDecoder.instinct.decode(JournalLine.self, from: Data($0)) }
    }

    public func report(_ id: String) throws -> RunReport {
        let all = try lines(id)
        guard let b = all.first, b.kind == .begin, let skill = b.skill else { throw InstinctError.unreadable("The log for this run is damaged.") }
        let done = all.filter { $0.kind == .done }, end = all.last { $0.kind == .end }
        let outcome: RunReport.Outcome = switch end?.message { case nil: .interrupted; case "stopped": .stopped; case "failed": .failed; default: .completed }
        let undone = all.contains { $0.kind == .undone && $0.index == nil }
        let reversible = done.contains { if case .ui = $0.operation { false } else { true } }
        return RunReport(id: id, skill: skill, name: b.name ?? "", version: b.version ?? 0, date: b.at, done: done.count,
                         failures: all.filter { $0.kind == .failed }.compactMap(\.message), outcome: outcome,
                         seconds: (all.last { $0.kind != .undone }?.at ?? b.at).timeIntervalSince(b.at), undone: undone, canUndo: reversible && !undone,
                         changes: done.map { switch $0.operation { case .move(let f, let t)?: "\(f) → \(t)"; case .write(let p, _, _)?: "Saved \(p)"
                            case .place(let s)?: "\(s.appName) to \(s.frame.spoken)"; case .ui(let e)?: "\(e.action.signature.replacingOccurrences(of: "|", with: " "))"; case nil: "" } })
    }

    public func history() -> [RunReport] {
        ((try? FileManager.default.contentsOfDirectory(atPath: runs.path)) ?? []).sorted(by: >).compactMap { try? report($0) }
    }

    /// Runs that never finished, most likely because the Mac or the app went down.
    public func interrupted() -> [RunReport] { history().filter { $0.outcome == .interrupted && !$0.undone } }

    /// Puts things back, last change first. Anything touched since is left alone and reported.
    @discardableResult
    public func undo(_ id: String, windows: WindowSystem? = nil) throws -> [String] {
        let all = try lines(id)
        guard let b = all.first, !all.contains(where: { $0.kind == .undone && $0.index == nil }) else { throw InstinctError.refused("This run was already undone.") }
        let j = try Journal(runs.appendingPathComponent(id).appendingPathComponent("journal.jsonl")), fm = FileManager.default
        var problems: [String] = [], finished = Set(all.filter { $0.kind == .done || $0.kind == .failed }.compactMap(\.index))
        var work = all.filter { $0.kind == .done }
        // An intent with no result: the move may or may not have happened. Look at the disk.
        for l in all where l.kind == .intent && !finished.contains(l.index ?? -1) {
            finished.insert(l.index ?? -1)
            if case .move(let f, let t)? = l.operation, let r = b.root, !fm.fileExists(atPath: r + "/" + f), fm.fileExists(atPath: r + "/" + t) { work.append(l) }
            if case .write? = l.operation { work.append(l) }
        }
        for l in work.reversed() {
            do {
                switch l.operation {
                case .move(let from, let to)?:
                    guard let root = b.root else { continue }
                    var st = stat()
                    guard lstat(root + "/" + to, &st) == 0, l.inode == nil || st.st_ino == l.inode else { throw InstinctError.notFound("\(to) was moved or replaced since.") }
                    _ = try Self.move(root: root, from: to, to: from)
                    // Remove folders this run created, if they are empty again.
                    for d in l.createdFolders ?? [] { let p = root + "/" + d; if (try? fm.contentsOfDirectory(atPath: p).filter { $0 != ".DS_Store" }.isEmpty) == true { rmdirQuietly(p) } }
                case .write(let path, let contents, _)?:
                    guard let root = b.root, let backup = l.backup else { continue }
                    let u = URL(fileURLWithPath: root).appendingPathComponent(path), now = try Data(contentsOf: u)
                    let old = try Data(contentsOf: runs.appendingPathComponent(id).appendingPathComponent(backup))
                    if now == old { continue }
                    guard Self.digest(now) == l.digest ?? Self.digest(Data(contents.utf8)) else { throw InstinctError.refused("\(path) was edited since. The earlier copy is kept in the run log.") }
                    try old.write(to: u, options: .atomic)
                case .place(let s)?:
                    guard let windows, let p = l.previous else { throw InstinctError.refused("Window control is not available.") }
                    _ = try windows.place(app: s.app, index: s.index, frame: p, display: s.display)
                case .ui?: problems.append("Steps inside an app cannot be undone from here."); continue
                case nil: continue
                }
                try j.write(JournalLine(kind: .undone, index: l.index))
            } catch { problems.append(error.localizedDescription) }
        }
        try j.write(JournalLine(kind: .undone))
        return Array(Set(problems)).sorted()
    }

    private func rmdirQuietly(_ p: String) {
        // rmdir refuses to remove anything that is not empty, which is exactly what we want.
        if rmdir(p) != 0, errno == ENOTEMPTY { return }
    }
}

extension JSONEncoder {
    static var instinct: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]; return e }
}
extension JSONDecoder { static var instinct: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d } }
