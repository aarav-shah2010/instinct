import AppKit
import InstinctCore
import InstinctMac

/// Uses real Accessibility on a real app: the test app in this repository, and nothing else.
enum LiveCheck {
    static let id = "app.instinct.testapp"
    static func run(app path: String) throws {
        guard Access.accessibility else { throw InstinctError.refused("Accessibility is off for this terminal, so nothing was checked.") }
        guard !Access.locked else { throw InstinctError.refused("The screen is locked, so nothing was checked.") }
        guard FileManager.default.fileExists(atPath: path) else { throw InstinctError.notFound("Use scripts/live-test.sh, which builds the test app first.") }
        var bad = 0
        func check(_ ok: Bool, _ s: String) { print(ok ? cyan("  ✓ " + s) : rose("  ✗ " + s)); if !ok { bad += 1 } }
        func open(_ shuffle: Bool) throws { try close(); let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = ["-g", "-n", path] + (shuffle ? ["--args", "--shuffle"] : []); try p.run(); p.waitUntilExit()
            for _ in 0..<50 where ((try? MacWindows(only: [id]).windows()) ?? []).isEmpty { Thread.sleep(forTimeInterval: 0.1) } }
        func close() throws { for a in NSRunningApplication.runningApplications(withBundleIdentifier: id) { a.terminate() }; for _ in 0..<30 where !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty { Thread.sleep(forTimeInterval: 0.1) } }
        defer { try? close() }
        let home = FileManager.default.temporaryDirectory.real.appendingPathComponent("instinct-live-\(UUID().uuidString.prefix(6))"); defer { try? FileManager.default.removeItem(at: home) }
        let st = try Studio(home: home), ui = MacDriver()
        try open(false)
        let seen = try ui.elements(app: id); func e(_ role: String, _ l: String) -> ElementPrint? { seen.first { $0.print.role == role && $0.print.label == l }?.print }
        guard let name = e("AXTextField", "Name"), let company = e("AXTextField", "Company"), let add = e("AXButton", "Add") else { throw InstinctError.notFound("The test app’s controls were not visible: \(seen.map(\.print.spoken))") }
        check(true, "sees the controls of a real app")
        check(seen.first { $0.print.label == "Password" }?.isSecure == true, "recognises the password field")
        func once(_ a: String, _ b: String) -> [UIEvent] { [.init(app: id, action: .enter(name, a)), .init(app: id, action: .enter(company, b)), .init(app: id, action: .press(add))] }
        let s = try st.approve(try st.teachSequence([once("Remi Okafor", "Halden Studio"), once("Dana Price", "Marigold Catering")])); guard case .sequence(let q) = s.body else { return }
        func go(_ v: [String]) throws -> RunReport { let p = try st.planner.plan(sequence: s, values: Dictionary(uniqueKeysWithValues: zip(q.inputs, v))); return try st.runner.run(p, accepting: Set(p.needsAttention.map(\.id)), ui: ui) }
        func people() throws -> String { let a = AXUIElementCreateApplication(NSRunningApplication.runningApplications(withBundleIdentifier: id)[0].processIdentifier); var out = "", queue = [a], i = 0
            while i < queue.count, i < 300 { var v: CFTypeRef?; if AXUIElementCopyAttributeValue(queue[i], kAXIdentifierAttribute as CFString, &v) == .success, v as? String == "people" { AXUIElementCopyAttributeValue(queue[i], kAXValueAttribute as CFString, &v); out = v as? String ?? "" }
                var c: CFTypeRef?; if AXUIElementCopyAttributeValue(queue[i], kAXChildrenAttribute as CFString, &c) == .success { queue += c as? [AXUIElement] ?? [] }; i += 1 }; return out }
        var r = try go(["Ash Whitcombe", "Quill Legal"]); check(r.failures.isEmpty, "types and presses, without the mouse" + (r.failures.isEmpty ? "" : ": \(r.failures)")); let got = try people(); check(got == "Ash Whitcombe, Quill Legal", "the app received exactly that: “\(got)”")
        do { try ui.perform(.enter(name, "x"), on: ui.elements(app: id).first { $0.isSecure }, app: id); check(false, "refuses a password field") } catch { check(true, "refuses a password field") }
        try open(true); r = try go(["Nana Osei", "Bright Harbour"]); let after = try people(); check(r.failures.isEmpty && after == "Nana Osei, Bright Harbour", "still right after every control moved")
        let mac = MacWindows(only: [id]), before = try mac.windows(); check(before.count == 1, "sees one window, of the test app only")
        _ = try mac.place(app: id, index: 0, frame: .init(x: 0, y: 0, w: 0.5, h: 1), display: before[0].display); let w = try st.approve(try st.teachWindows(before: before, after: mac.windows()))
        _ = try mac.place(app: id, index: 0, frame: before[0].frame, display: before[0].display); let wr = try st.runner.run(st.planner.plan(windows: w, on: mac), windows: mac); let now = try mac.windows()[0].frame
        check(wr.done == 1 && now.distance(.init(x: 0, y: 0, w: 0.5, h: 1)) < 0.03, "puts a real window on the \(now.spoken)")
        let undone = try st.runner.undo(wr.id, windows: mac), back = try mac.windows()[0].frame; check(undone.isEmpty && back.distance(before[0].frame) < 0.03, "and back again")
        if bad > 0 { throw InstinctError.refused("\(bad) checks failed.") } }
}

extension LiveCheck {
    /// Uses the packaged app the way a person would, button by button, in a throwaway library.
    static func instinct(app path: String) throws {
        guard Access.accessibility else { throw InstinctError.refused("Accessibility is off for this terminal, so nothing was checked.") }
        guard !Access.locked else { throw InstinctError.refused("The screen is locked, so nothing was checked.") }
        let id = "app.instinct.mac", ui = MacDriver(), home = FileManager.default.temporaryDirectory.real.appendingPathComponent("instinct-app-\(UUID().uuidString.prefix(6))")
        guard NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { throw InstinctError.refused("Instinct is already open. Quit it first.") }
        let p = Process(); p.executableURL = URL(fileURLWithPath: path).appendingPathComponent("Contents/MacOS/Instinct"); p.environment = ProcessInfo.processInfo.environment.merging(["INSTINCT_HOME": home.path]) { $1 }; try p.run()
        defer { p.terminate(); p.waitUntilExit(); try? FileManager.default.removeItem(at: home) }
        func wait(_ what: String, _ f: (UINode) -> Bool) throws -> UINode { for _ in 0..<40 { if let n = try? ui.elements(app: id).first(where: f) { return n }; Thread.sleep(forTimeInterval: 0.25) }
            throw InstinctError.notFound("Never saw \(what). On screen: \(((try? ui.elements(app: id)) ?? []).map(\.print.spoken).joined(separator: ", "))") }
        func press(_ l: String) throws { let n = try wait("“\(l)”") { $0.print.role == "AXButton" && $0.print.label.hasPrefix(l) && $0.isEnabled }; try ui.perform(.press(n.print), on: n, app: id); print(cyan("  ✓ ") + n.print.label) }
        func files() -> [String] { let d = home.appendingPathComponent("Practice"); return ((try? FileManager.default.subpathsOfDirectory(atPath: d.path)) ?? []).filter { $0.hasSuffix(".pdf") } }
        try press("Try it on practice files")
        try press("Rename this one"); let f = try wait("the name field") { $0.print.role == "AXTextField" && $0.print.label.hasPrefix("New name for") }; try ui.perform(.enter(f.print, "Invoices/2026-04 Halden Studio"), on: f, app: id); print(cyan("  ✓ ") + "typed a name for one file")
        try press("Teach"); try press("Invoices/2026-06 Pilar"); guard files().allSatisfy({ !$0.contains("Invoices/") }) else { throw InstinctError.refused("Files moved before approval.") }
        try press("Rename 9 files"); for _ in 0..<20 where files().filter({ $0.contains("Invoices/") }).count < 9 { Thread.sleep(forTimeInterval: 0.2) }
        guard files().filter({ $0.contains("Invoices/") }).count == 9 else { throw InstinctError.refused("Expected 9 filed documents, found \(files())") }; print(cyan("  ✓ ") + "9 files are really there")
        try press("Let five more arrive"); try press("Rename 4 files"); Thread.sleep(forTimeInterval: 1); guard files().contains(where: { $0.hasSuffix("Invoices/2026-10 Bright Harbour Dental.pdf") }) else { throw InstinctError.refused("The unseen files were not filed.") }; print(cyan("  ✓ ") + "4 unseen files filed")
        try press("Undo"); Thread.sleep(forTimeInterval: 0.6); guard files().contains(where: { $0.hasSuffix("/att00031.pdf") }) else { throw InstinctError.refused("Undo did not restore the files.") }; print(cyan("  ✓ ") + "undone")
    }
}
