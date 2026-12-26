import AppKit
import SwiftUI
import WebKit
import InstinctCore

/// Takes the pictures in the documentation by using the app: `InstinctApp --shots <folder>`.
/// It photographs only its own windows, so it needs no screen recording permission.
@MainActor final class Shots {
    let app: AppDelegate, out: URL
    init(_ a: AppDelegate, _ o: URL) { app = a; out = o }
    private typealias Grab = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    private static let grab: Grab? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage").map { unsafeBitCast($0, to: Grab.self) }
    private func shoot(_ n: String, _ w: NSWindow? = nil) {
        guard let w = w ?? app.window, let i = Self.grab?(.null, 1 << 3, UInt32(w.windowNumber), 1 << 0)?.takeRetainedValue() else { return print("could not photograph \(n)") }
        try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(n + ".png")); print(n) }
    private func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    func start() { LightRenderer.always = true; app.showMain(); Task { if CommandLine.arguments.contains("--film") { await film() } else { await play() }; NSApp.terminate(nil) } }
    // The page is used through the same functions its buttons call.
    private var page: WKWebView? { func find(_ v: NSView) -> WKWebView? { (v as? WKWebView) ?? v.subviews.lazy.compactMap(find).first }; return app.window.contentView.flatMap(find) }
    private func js(_ s: String) async { _ = try? await page?.callAsyncJavaScript(s, arguments: [:], in: nil, contentWorld: .page) }
    private func type(_ t: String) async { for n in 1...t.count { await js("const e=document.querySelector('.type input');e.value=\"\(t.prefix(n))\";e.dispatchEvent(new Event('input'))"); await wait(0.05) } }
    private func answer() async { await js("const q=instinct.S.look.ask;if(q){const f=instinct.S.mind.items[q.index].rec.f;instinct.answer(q.index,f['text.title']==='Invoice'?'Invoices/'+f['text.Date'].slice(0,7)+' '+f['text.From']+'.pdf':null)}") }
    private func press() async { await js("document.querySelector('#acts .go').click()") }
    /// The opening lesson, typed at a human pace, as an animated GIF for the README.
    private func film() async {
        let m = app.model!; await wait(1); m.practise(); await wait(0.9); guard case .lesson(let l) = m.screen, let w = app.window else { return }
        var frames: [CGImage] = [], rolling = true; let fps = 12.0, width = 860
        let camera = Task { while rolling { let t = Date()
            if let i = Self.grab?(.null, 1 << 3, UInt32(w.windowNumber), 1 << 0)?.takeRetainedValue() { let h = i.height * width / i.width
                if let c = CGContext(data: nil, width: width, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) { c.interpolationQuality = .high; c.setFillColor(CGColor(red: 0.05, green: 0.07, blue: 0.12, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: width, height: h)); c.draw(i, in: CGRect(x: 0, y: 0, width: width, height: h)); c.makeImage().map { frames.append($0) } } }
            await wait(max(0.001, 1 / fps - Date().timeIntervalSince(t))) } }
        await wait(0.7); await js("instinct.edit(instinct.S.mind.items.findIndex(x=>x.label.includes('Document (3)')))"); await type("Invoices/2026-04 Halden Studio"); await wait(0.8); await js("instinct.commit()"); await wait(2); await answer(); await wait(1.9)
        await js("instinct.approve()"); await wait(2.2); rolling = false; _ = l; await camera.value
        guard let d = CGImageDestinationCreateWithURL(out.appendingPathComponent("lesson.gif") as CFURL, "com.compuserve.gif" as CFString, frames.count, nil) else { return }
        CGImageDestinationSetProperties(d, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for (n, f) in frames.enumerated() { CGImageDestinationAddImage(d, f, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: n == frames.count - 1 ? 2.5 : 1 / fps]] as CFDictionary) }
        print(CGImageDestinationFinalize(d) ? "film, \(frames.count) frames" : "film failed") }

    private func play() async {
        let m = app.model!; await wait(2.5); shoot("home")
        m.practise(); await wait(1.2); guard case .lesson(let l) = m.screen else { return print("no lesson") }
        shoot("lesson-start")
        await js("instinct.edit(instinct.S.mind.items.findIndex(x=>x.label.includes('Document (3)')))"); await type("Invoices/2026-04 Halden Studio"); await wait(1); shoot("lesson-learned"); await js("instinct.commit()"); await wait(1.4); shoot("lesson-asked")
        await answer(); await wait(1.6); shoot("lesson-answered"); await js("instinct.approve()"); await wait(2.4); shoot("lesson-done")
        await press(); await wait(2.2); shoot("lesson-unseen"); await press(); await wait(2); shoot("lesson-end"); print(l.phase)
        m.practiseTable(); await wait(1); shoot("table-start"); guard case .lesson(let t) = m.screen else { return }
        t.newColumns = ["Total"]; t.cells = ["Contact": [0: "Maja Lindqvist"], "Client": [0: "Northwind Paper"], "Signed": [0: "2026-03-14"], "Total": [0: "1140"]]; t.refresh(); await wait(1.6); shoot("table")
        if let s = m.skills.first {
            if let it = try? m.studio.store.head(s.id), case .files(let f) = it.body, let (_, r) = try? f.pending(), let x = r.first { _ = try? m.studio.correct(s.id, record: x, output: nil) }
            m.reload(); m.go(.skill(s.id)); await wait(1.6); shoot("skill") }
        m.go(.activity); await wait(1); shoot("activity"); m.go(.settings); await wait(1); shoot("settings")
        app.togglePalette(); await wait(1.5); shoot("palette", app.palette); app.togglePalette()
        if let u = try? Practice.folder(in: m.studio.store.home) { try? Practice.write(Practice.documents, to: u); m.watch(.folder(u)); await wait(0.8)
            let to = u.appendingPathComponent("Invoices"); try? FileManager.default.createDirectory(at: to, withIntermediateDirectories: true); try? FileManager.default.moveItem(at: u.appendingPathComponent("scan_0231.pdf"), to: to.appendingPathComponent("2026-03 Northwind Paper.pdf")); await wait(1.8); shoot("teach", app.hud); m.finishWatching(); await wait(1.4); shoot("after-finder") }
    }
}

/// The app icon: every reading threaded through the one example, coming out as a single cord.
enum Icon {
    static func write(to u: URL) {
        let n = 1024, s = CGColorSpace(name: CGColorSpace.sRGB)!, c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: s, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        func ink(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
        let box = CGRect(x: 100, y: 100, width: 824, height: 824), shape = Path(roundedRect: box, cornerRadius: 186, style: .continuous).cgPath
        c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: CGColor(gray: 0, alpha: 0.35)); c.addPath(shape); c.setFillColor(ink(0.835, 0.886, 0.863)); c.fillPath(); c.restoreGState(); c.addPath(shape); c.clip()
        // y runs upwards. The sheet is seen a little from above.
        let eye = CGPoint(x: 512, y: 452), sheet = CGMutablePath(); sheet.addLines(between: [CGPoint(x: 150, y: 372), CGPoint(x: 874, y: 372), CGPoint(x: 760, y: 540), CGPoint(x: 264, y: 540)]); sheet.closeSubpath()
        func cord(_ from: CGFloat, _ to: CGFloat) { for k in 0..<60 { let v = Double(k) / 59, x = 512 + (v - 0.5) * 50; c.setStrokeColor(ink(0.77 * (0.72 + 0.36 * sin(v * .pi)), 0.125, 0.227)); c.setLineWidth(3); c.move(to: CGPoint(x: x, y: from)); for q in 0...30 { let y = from + (to - from) * CGFloat(q) / 30; c.addLine(to: CGPoint(x: x + 3 * sin(Double(y) / 16 + v * 9), y: y)) }; c.strokePath() } }
        cord(372, 60)
        c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -14), blur: 26, color: ink(0.06, 0.13, 0.11, 0.35)); c.addPath(sheet); c.setFillColor(ink(0.984, 0.988, 0.973)); c.fillPath(); c.restoreGState()
        c.setFillColor(ink(0.06, 0.13, 0.11, 0.8)); c.fillEllipse(in: CGRect(x: eye.x - 44, y: eye.y - 19, width: 88, height: 38))
        let dyes = [(0.77, 0.125, 0.227), (0.90, 0.60, 0.07), (0.14, 0.28, 0.56), (0.10, 0.52, 0.44), (0.77, 0.125, 0.227), (0.50, 0.30, 0.17)]
        for k in 0..<150 { let v = (Double(k) * 0.6180339887).truncatingRemainder(dividingBy: 1), d = dyes[k % 6], top = CGPoint(x: 512 + (v - 0.5) * 1040, y: 960), end = CGPoint(x: eye.x + (v - 0.5) * 60, y: eye.y - 4), lit = 0.8 + 0.3 * sin(Double(k) * 1.7)
            c.setStrokeColor(ink(d.0 * lit, d.1 * lit, d.2 * lit)); c.setLineWidth(5); c.setLineCap(.round); c.move(to: end); c.addCurve(to: top, control1: CGPoint(x: end.x, y: 640), control2: CGPoint(x: top.x, y: 700)); c.strokePath() }
        c.setStrokeColor(ink(0.77, 0.125, 0.227)); c.setLineWidth(9); c.addArc(center: .zero, radius: 0, startAngle: 0, endAngle: 0, clockwise: false); c.beginPath(); c.saveGState(); c.translateBy(x: eye.x, y: eye.y); c.scaleBy(x: 1, y: 0.43); c.addArc(center: .zero, radius: 46, startAngle: .pi, endAngle: 2 * .pi, clockwise: false); c.restoreGState(); c.strokePath()
        try? NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])?.write(to: u) }
}
