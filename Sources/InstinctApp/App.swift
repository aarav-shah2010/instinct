import AppKit
import SwiftUI
import InstinctCore
import InstinctMac

@main @MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate!
    static func main() { let a = NSApplication.shared; shared = AppDelegate(); a.delegate = shared; a.setActivationPolicy(.regular); a.run() }

    var model: AppModel!, window: NSWindow!, palette: FloatingPanel?, hud: FloatingPanel?, status: NSStatusItem?
    func applicationDidFinishLaunching(_ n: Notification) {
        if let i = CommandLine.arguments.firstIndex(of: "--icon") { Icon.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])); return NSApp.terminate(nil) }
        let args = CommandLine.arguments, attack = args.firstIndex(of: "--attack").map { URL(fileURLWithPath: args[$0 + 1]) }, shots = args.firstIndex(of: "--shots").map { URL(fileURLWithPath: args[$0 + 1]) }
        do { model = try AppModel(home: (shots ?? attack).map { $0.appendingPathComponent(".home") } ?? SkillStore.defaultHome) }
        catch { let a = NSAlert(); a.messageText = "Instinct could not open its storage"; a.informativeText = error.localizedDescription; a.runModal(); return NSApp.terminate(nil) }
        model.openMain = { [weak self] in self?.showMain() }; model.openHUD = { [weak self] in self?.showHUD() }; model.closeHUD = { [weak self] in self?.hud?.close(); self?.hud = nil }
        menus()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Instinct"; window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden; window.isReleasedWhenClosed = false; window.minSize = NSSize(width: 980, height: 660); window.backgroundColor = NSColor(Ink.deep); window.appearance = NSAppearance(named: .aqua)
        window.contentView = NSHostingView(rootView: Root().environment(model)); window.center()
        if let shots { Shots(self, shots).start(); return }
        if let attack { HostCheck(self, attack).start(); return }
        window.setFrameAutosaveName("main"); showMain()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength); item.button?.image = NSImage(systemSymbolName: "scribble.variable", accessibilityDescription: "Instinct"); status = item
        let m = NSMenu(); m.addItem(entry("Ask Instinct", #selector(togglePalette))); m.addItem(entry("Open Instinct", #selector(showMain))); m.addItem(.separator()); m.addItem(entry("Stop everything", #selector(stop))); m.addItem(.separator()); m.addItem(withTitle: "Quit Instinct", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); item.menu = m
        var ok = Hotkeys.shared.register(1, key: Hotkeys.space, modifiers: Hotkeys.controlOption) { [weak self] in self?.togglePalette() }
        ok = Hotkeys.shared.register(2, key: Hotkeys.escape, modifiers: Hotkeys.controlOption) { [weak self] in self?.stop() } && ok
        if !ok { model.error = "Another app is using one of Instinct’s shortcuts. The menu bar item does the same things." }
    }
    private func entry(_ t: String, _ s: Selector, _ k: String = "") -> NSMenuItem { let i = NSMenuItem(title: t, action: s, keyEquivalent: k); i.target = self; return i }
    private func menus() {
        let bar = NSMenu()
        func add(_ t: String, _ items: [NSMenuItem]) { let i = NSMenuItem(), m = NSMenu(title: t); items.forEach(m.addItem); i.submenu = m; bar.addItem(i) }
        add("Instinct", [NSMenuItem(title: "About Instinct", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""), .separator(), entry("Settings…", #selector(settings), ","), .separator(), NSMenuItem(title: "Hide Instinct", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"), NSMenuItem(title: "Quit Instinct", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")])
        add("File", [entry("New Lesson", #selector(home), "n"), entry("Practice Lesson", #selector(practise)), entry("Import Skill…", #selector(importSkill), "o"), .separator(), NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")])
        add("Edit", [NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"), NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"), NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"), NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"), NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")])
        add("Window", [NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")])
        NSApp.mainMenu = bar }
    @objc func showMain() { window.makeKeyAndOrderFront(nil); NSApp.activate() }
    @objc func home() { model.go(.home); showMain() }
    @objc func settings() { model.go(.settings); showMain() }
    @objc func practise() { model.practise() }
    @objc func importSkill() { model.importSkill() }
    @objc func stop() { model.stopEverything() }
    @objc func togglePalette() {
        if let p = palette { p.close(); palette = nil; return }
        let p = FloatingPanel(Palette { [weak self] in self?.palette?.close(); self?.palette = nil }.environment(model), size: NSSize(width: 620, height: 180)); palette = p
        if let s = NSScreen.main?.visibleFrame { p.setFrameTopLeftPoint(NSPoint(x: s.midX - 310, y: s.maxY - s.height * 0.2)) }; p.makeKeyAndOrderFront(nil) }
    func showHUD() { let p = FloatingPanel(TeachHUD().environment(model), size: NSSize(width: 360, height: 320)); hud = p; if let s = NSScreen.main?.visibleFrame { p.setFrameTopLeftPoint(NSPoint(x: s.maxX - 384, y: s.maxY - 24)) }; p.orderFrontRegardless() }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { showMain(); return true }
    func application(_ a: NSApplication, open urls: [URL]) { for u in urls where u.pathExtension == "instinct" { model.attempt { let s = try model.studio.store.importSkill(Data(contentsOf: u)); model.reload(); model.go(.skill(s.id)) }; showMain() } }
}
