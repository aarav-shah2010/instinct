import AppKit
import WebKit
import InstinctCore

/// Uses the page button by button, then attacks the bridge between it and the engine: `InstinctApp --attack <folder>`. Exits with an error if anything is wrong.
@MainActor final class HostCheck {
    let app: AppDelegate, home: URL
    private var bad = 0
    init(_ a: AppDelegate, _ h: URL) { app = a; home = h }
    private func check(_ ok: Bool, _ s: String) { print((ok ? "  ✓ " : "  ✗ ") + s); if !ok { bad += 1 } }
    private func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    private var page: WKWebView? { func find(_ v: NSView) -> WKWebView? { (v as? WKWebView) ?? v.subviews.lazy.compactMap(find).first }; return app.window.contentView.flatMap(find) }
    private func js(_ s: String) async -> Any? { do { return try await page?.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page) } catch { return "threw \(error.localizedDescription)" } }
    private func tree(_ u: URL) -> [String] { (FileManager.default.enumerator(atPath: u.path)?.allObjects as? [String] ?? []).sorted() }
    private func lesson() async -> (Lesson, URL)? { app.model.practise(); for _ in 0..<60 { await wait(0.1); if await js("return instinct.S.mind?.items.length ?? 0") as? Int == 12 { break } }
        guard case .lesson(let l) = app.model.screen, case .files(let u) = l.subject else { check(false, "a lesson opens"); return nil }; return (l, u) }
    private let teach = "const m=instinct.S.mind,i=m.items.findIndex(x=>x.label==='Document (3).pdf'),j=m.items.findIndex(x=>x.label==='scan_0240.pdf');const L=[{i,out:'Invoices/2026-04 Halden Studio.pdf'},{i:j,out:'Invoices/2026-06 Pilar & Sons.pdf'}];const send=b=>webkit.messageHandlers.instinct.postMessage(b);"

    func start() { LightRenderer.always = true; app.showMain(); Task { await run(); print(bad == 0 ? "All held" : "\(bad) failed"); fflush(stdout); exit(bad == 0 ? 0 : 1) } }
    private func run() async { await use(); await attack() }
    /// Presses the button whose words start this way. Real clicks on real elements, so what is covered or disabled fails.
    private func press(_ t: String) async { var r = ""; for _ in 0..<30 { r = await js("const b=[...document.querySelectorAll('button')].find(b=>(b.getAttribute('aria-label')||b.textContent).trim().startsWith('\(t)')&&b.offsetParent&&!b.disabled);if(!b)return 'missing';b.scrollIntoView({block:'center'});const q=b.getBoundingClientRect(),e=document.elementFromPoint(q.x+q.width/2,q.y+q.height/2);if(!b.contains(e))return 'covered by '+(e?.className||e?.tagName);b.click();return 'ok'") as? String ?? "?"; if r == "ok" { break }; await wait(0.1) }; check(r == "ok", t + (r == "ok" ? "" : ": \(r)")); await wait(0.3) }
    private func use() async {
        guard let (l, u) = await lesson() else { return }; let before = tree(u).filter { $0.hasSuffix(".pdf") }, filed = { self.tree(u).filter { $0.hasPrefix("Invoices/") && $0.hasSuffix(".pdf") } }
        await press("Rename this one"); _ = await js("const e=document.querySelector('.type input');e.focus();document.execCommand('insertText',false,'Invoices/2026-04 Halden Studio')"); await wait(0.3); await press("Teach"); await wait(1)
        if await js("return !!instinct.S.look.ask") as? Bool == true { await press("Invoices/2026-06 Pilar"); await wait(0.6) }
        check(filed().isEmpty, "nothing has moved before approval"); await press("Rename 9 files"); await wait(1.2); check(filed().count == 9 && filed().contains("Invoices/2026-04 Halden Studio.pdf"), "9 files are really there")
        check(l.saved != nil && app.model.skills.count == 1, "the skill is in the library"); await press("Let five more arrive"); await wait(1); await press("Rename 4 files"); await wait(1.2)
        check(filed().count == 13 && filed().contains("Invoices/2026-10 Bright Harbour Dental.pdf") && tree(u).contains("Lease addendum.pdf"), "4 of 5 unseen files are filed and the lease is left alone")
        await press("Undo"); await wait(1); check(filed().count == 9, "undo takes back only the last run")
        guard let (l3, u3) = await lesson() else { return }; await press("Rename this one"); _ = await js("document.querySelector('.type input').focus();document.execCommand('insertText',false,'Invoices/2026-04 Halden Studio')"); await press("Teach"); await wait(0.8); await press("Invoices/2026-06 Pilar"); await wait(0.5); await press("Rename 9 files"); await wait(1.2)
        await press("Undo"); await wait(1); check(tree(u3).filter { $0.hasSuffix(".pdf") } == before && l3.saved == nil && app.model.skills.count == 1, "undoing the first run puts every file back and reopens the lesson")
        await press("Save for later"); await wait(1); check(app.model.skills.count == 2 && tree(u3).filter { $0.hasSuffix(".pdf") } == before, "a skill can be kept without running it") }
    private func attack() async {
        guard let (l, u) = await lesson() else { return }; let before = tree(u)
        _ = await js(teach + "send({type:'approve',lessons:L,shown:{}})"); await wait(1.5)
        check(tree(u) == before, "a page that showed nothing moves nothing")
        _ = await js(teach + "send({type:'approve',lessons:L,shown:Object.fromEntries(m.items.map(x=>[x.label,'../../stolen/'+x.label]))})"); await wait(1.5)
        check(tree(u) == before && l.saved == nil, "a page that showed other names moves nothing and saves nothing")
        _ = await js(teach + "send({type:'approve',lessons:L,shown:{'att00017.pdf':'Invoices/2026-05 Osprey Couriers.pdf','New Doc 7.pdf':'Invoices/wrong.pdf'}})"); await wait(2)
        let now = Set(tree(u)); check(now.contains("Invoices/2026-05 Osprey Couriers.pdf") && now.contains("New Doc 7.pdf") && now.filter { $0.hasPrefix("Invoices/") }.count == 1, "only the names that match exactly are used")
        _ = await js("webkit.messageHandlers.instinct.postMessage({type:'undo',first:true})"); await wait(1); check(tree(u).filter { $0.hasSuffix(".pdf") } == before.filter { $0.hasSuffix(".pdf") }, "undo puts that back")

        guard let (l2, u2) = await lesson() else { return }; let b2 = tree(u2)
        for out in ["../../../../escaped.pdf", "/etc/escaped.pdf", "~/escaped.pdf"] { _ = await js("const m=instinct.S.mind;webkit.messageHandlers.instinct.postMessage({type:'approve',lessons:[{i:0,out:'\(out)'}],shown:{[m.items[0].label]:'\(out)'}})"); await wait(1) }
        let outside = [u2.deletingLastPathComponent().deletingLastPathComponent(), home, home.deletingLastPathComponent(), URL(fileURLWithPath: "/etc"), FileManager.default.homeDirectoryForCurrentUser].contains { FileManager.default.fileExists(atPath: $0.appendingPathComponent("escaped.pdf").path) }
        check(!outside, "a name cannot leave the folder it was allowed"); check(tree(u2).filter { $0.hasSuffix(".pdf") }.count == b2.filter { $0.hasSuffix(".pdf") }.count, "no file is lost trying"); _ = l2
        for junk in ["'hello'", "{}", "{type:7}", "{type:'approve'}", "{type:'approve',lessons:[{i:99999,out:'x'},{i:-1,out:'y'},{i:0}],shown:7}", "{type:'run',shown:null}", "{type:'undo'}", "{type:'delete',path:'/'}", "null"] { _ = await js("webkit.messageHandlers.instinct.postMessage(\(junk))") }
        await wait(1); check(tree(u2).filter { $0.hasSuffix(".pdf") }.count == b2.filter { $0.hasSuffix(".pdf") }.count, "nonsense messages change nothing and do not crash it")

        guard await lesson() != nil else { return }
        check((await js("try{const r=await fetch('https://example.com/');return 'open'}catch(e){return 'closed'}") as? String) == "closed", "the page cannot reach the internet")
        check((await js("return await new Promise(r=>{const i=new Image();i.onload=()=>r('open');i.onerror=()=>r('closed');i.src='https://example.com/favicon.ico?leak';setTimeout(()=>r('closed'),3000)})") as? String) == "closed", "not through a picture either")
        for p in ["/../../../../../../../../etc/hosts", "/%2e%2e/%2e%2e/Package.swift", "/..%2f..%2fInfo.plist", "/check.mjs"] { let r = await js("try{const r=await fetch('instinct://app\(p)');return r.ok?'open':'closed'}catch(e){return 'closed'}") as? String; check(r == "closed", "it cannot read \(p)") }
        _ = await js("location.href='https://example.com/'"); await wait(1.5); check(page?.url?.scheme == "instinct", "and it cannot be sent anywhere else")
        _ = await js("const f=document.createElement('iframe');f.src='https://example.com';document.body.append(f);window.open('https://example.com')"); await wait(1); check((await js("return document.querySelector('iframe').contentDocument===null||!document.querySelector('iframe').contentDocument.body?.innerText") as? Bool) == true, "nor open a window inside itself")
    }
}
