import SwiftUI
import WebKit
import InstinctCore

/// The loom, shared with the browser version. The page draws, asks and previews; it can only send words back.
/// Every rename is worked out again by the Swift engine, compared with what was on screen, and run by the same guarded runner as everything else.
struct LoomView: NSViewRepresentable {
    let lesson: Lesson, app: AppModel
    func makeCoordinator() -> LoomHost { LoomHost(lesson, app) }
    func makeNSView(context: Context) -> WKWebView { context.coordinator.view }
    func updateNSView(_ v: WKWebView, context: Context) {}
    static func dismantleNSView(_ v: WKWebView, coordinator c: LoomHost) { c.close() }
}

@MainActor final class LoomHost: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let lesson: Lesson, app: AppModel, view: WKWebView
    static let web: URL = {
        if let r = Bundle.main.resourceURL?.appendingPathComponent("web"), FileManager.default.fileExists(atPath: r.appendingPathComponent("index.html").path) { return r }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("web") }()

    init(_ l: Lesson, _ a: AppModel) {
        lesson = l; app = a
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); c.setURLSchemeHandler(Pages(), forURLScheme: "instinct"); c.preferences.isElementFullscreenEnabled = false
        view = WKWebView(frame: .zero, configuration: c); super.init()
        c.userContentController.add(Weak(self), name: "instinct"); view.navigationDelegate = self; view.setValue(false, forKey: "drawsBackground"); view.allowsMagnification = false
        // Only while taking pictures: WebKit pauses a page whose window is behind others.
        let s = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:"); if LightRenderer.always, view.responds(to: s) { typealias F = @convention(c) (AnyObject, Selector, Bool) -> Void; unsafeBitCast(view.method(for: s), to: F.self)(view, s, false) }
        view.load(URLRequest(url: URL(string: "instinct://app/index.html?host")!)) }
    func close() { view.configuration.userContentController.removeAllScriptMessageHandlers(); view.stopLoading() }

    /// Nothing but its own pages. A link or a script cannot take it anywhere else.
    func webView(_ v: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy { a.request.url?.scheme == "instinct" ? .allow : .cancel }

    private func send(_ event: String, _ body: [String: Any] = [:]) { view.callAsyncJavaScript("instinct.hosted(m)", arguments: ["m": body.merging(["event": event]) { a, _ in a }], in: nil, in: .page, completionHandler: nil) }
    private func items(_ from: Int = 0) -> [[String: Any]] { zip(lesson.files, lesson.records).dropFirst(from).map { ["label": $0.path, "fields": $1.fields] } }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let b = m.body as? [String: Any], let type = b["type"] as? String else { return }
        let lessons = (b["lessons"] as? [[String: Any]])?.compactMap { l in (l["i"] as? Int).map { ($0, l["out"] as? String) } }, shown = b["shown"] as? [String: String] ?? [:], name = b["name"] as? String
        switch type {
        case "ready": send("open", ["items": items(), "practice": lesson.practice, "prior": lesson.studio.prior.personal])
        case "approve": learn(lessons ?? [], name) { [self] in run(shown) }
        case "save": learn(lessons ?? [], name) { [self] in if let s = lesson.save() { app.go(.skill(s.id)) } else { send("failed", ["why": lesson.message ?? "It could not be saved."]) } }
        case "run": lesson.whenSettled { [self] in run(shown) }
        case "undo": undo(b["first"] as? Bool ?? false)
        case "more": lesson.deliverMore(); lesson.whenSettled { [self] in let new = Set(Practice.later.map(\.name)); send("more", ["items": zip(lesson.files, lesson.records).filter { new.contains($0.0.path) }.map { ["label": $0.path, "fields": $1.fields] }]) }
        case "stop": lesson.studio.runner.stopSwitch.stop()
        case "close": if let s = lesson.saved { app.go(.skill(s.id)) } else { app.go(.home) }
        default: break }
    }
    private func learn(_ l: [(Int, String?)], _ name: String?, then: @escaping () -> Void) {
        guard lesson.saved == nil else { return then() }
        lesson.edits = Dictionary(l.filter { lesson.files.indices.contains($0.0) }.map { ($0.0, $0.1) }, uniquingKeysWith: { $1 }); lesson.answered = Set(l.dropFirst().map(\.0)); if let n = name, !n.isEmpty { lesson.name = n; lesson.named = true }
        lesson.refresh(); lesson.whenSettled(then) }
    /// The page showed what would happen. The engine that acts must have come to exactly the same names, or that file is not touched.
    private func run(_ shown: [String: String]) {
        guard let plan = lesson.plan else { return send("failed", ["why": lesson.message ?? "There is nothing to run."]) }
        let root = (plan.root ?? "") + "/", rel = { (p: String) in p.hasPrefix(root) ? String(p.dropFirst(root.count)) : p }; var differs = 0
        lesson.skipped = Set(plan.items.filter { i in guard case .move(let f, let t)? = i.operation, i.status == .ready else { return false }; let ok = shown[rel(f).precomposedStringWithCanonicalMapping] == rel(t).precomposedStringWithCanonicalMapping; if !ok { differs += 1 }; return !ok }.map(\.id))
        let held = plan.needsAttention.count
        guard lesson.readyCount > 0 else { return send("failed", ["why": differs > 0 ? "The names on screen are out of date, so nothing was moved." : "Nothing could be moved. \(plan.notes.first ?? "")"]) }
        lesson.whenDone { [self] r in
            if let r { send("done", ["done": r.done, "canUndo": r.canUndo, "skill": lesson.saved?.name ?? "", "problems": r.failures + (differs > 0 ? ["\(differs) did not match what was shown and were left alone."] : []) + (held > 0 ? ["\(held) held back."] : [])]) } else { send("failed", ["why": lesson.message ?? "It stopped."]) } }
        lesson.run() }
    private func undo(_ first: Bool) {
        lesson.undo(); let why = lesson.message
        if first, let s = lesson.saved { try? lesson.studio.remove(s.id); lesson.saved = nil; if case .files(let u) = lesson.subject { try? lesson.loadFiles(u) }; lesson.refresh(); app.reload() }
        send("undone", ["why": why ?? lesson.notes.first ?? "Everything is back where it was."]) }

    /// WebKit keeps its handlers alive; this does not keep the lesson alive with them.
    private final class Weak: NSObject, WKScriptMessageHandler { weak var to: LoomHost?; init(_ t: LoomHost) { to = t }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { to?.userContentController(c, didReceive: m) } }
}

/// Serves the page from inside the app. No server, no port, no network.
final class Pages: NSObject, WKURLSchemeHandler {
    private static let types = ["html": "text/html", "js": "text/javascript", "css": "text/css", "svg": "image/svg+xml", "woff2": "font/woff2"]
    func webView(_ v: WKWebView, start t: WKURLSchemeTask) {
        let base = MainActor.assumeIsolated { LoomHost.web }.standardizedFileURL, u = t.request.url!, f = base.appendingPathComponent(u.path).standardizedFileURL
        guard f.path.hasPrefix(base.path + "/"), let type = Self.types[f.pathExtension], let d = try? Data(contentsOf: f), let r = HTTPURLResponse(url: u, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": type + (type.hasPrefix("text") ? "; charset=utf-8" : ""), "Content-Length": "\(d.count)"]) else { return t.didFailWithError(URLError(.fileDoesNotExist)) }
        t.didReceive(r); t.didReceive(d); t.didFinish() }
    func webView(_ v: WKWebView, stop t: WKURLSchemeTask) {}
}
