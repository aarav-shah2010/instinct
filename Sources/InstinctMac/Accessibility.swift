import AppKit
import ApplicationServices
import InstinctCore

struct AX {
    static func value(_ e: AXUIElement, _ a: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil }
    static func string(_ e: AXUIElement, _ a: String) -> String { (value(e, a) as? String) ?? "" }
    static func elements(_ e: AXUIElement, _ a: String) -> [AXUIElement] { (value(e, a) as? [AXUIElement]) ?? [] }
    static func element(_ e: AXUIElement, _ a: String) -> AXUIElement? { value(e, a).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil } }
    static func frame(_ e: AXUIElement) -> CGRect? {
        guard let p = value(e, kAXPositionAttribute), let s = value(e, kAXSizeAttribute) else { return nil }
        var o = CGPoint.zero, z = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &o), AXValueGetValue(s as! AXValue, .cgSize, &z) else { return nil }; return CGRect(origin: o, size: z) }
    static func set(_ e: AXUIElement, _ r: CGRect) {
        var o = r.origin, s = r.size
        // Size, position, size: apps clamp to the screen they are on, so one pass is not always enough.
        for (a, v) in [(kAXSizeAttribute, AXValueCreate(.cgSize, &s)!), (kAXPositionAttribute, AXValueCreate(.cgPoint, &o)!), (kAXSizeAttribute, AXValueCreate(.cgSize, &s)!)] { AXUIElementSetAttributeValue(e, a as CFString, v) } }
    static func label(_ e: AXUIElement) -> String {
        for a in [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute] { let s = string(e, a); if !s.isEmpty { return String(s.prefix(80)) } }
        if let t = element(e, kAXTitleUIElementAttribute) { let s = string(t, kAXValueAttribute); if !s.isEmpty { return String(s.prefix(80)) } }
        return "" }
    static func isSecure(_ e: AXUIElement) -> Bool { string(e, kAXSubroleAttribute) == (kAXSecureTextFieldSubrole as String) }
    static func print(_ e: AXUIElement) -> ElementPrint {
        var path: [String] = [], cur = element(e, kAXParentAttribute), role = string(e, kAXRoleAttribute), ordinal = 0
        if role.isEmpty { role = "AXUnknown" }
        if let p = cur { let same = elements(p, kAXChildrenAttribute).filter { string($0, kAXRoleAttribute) == role }; ordinal = same.firstIndex { CFEqual($0, e) } ?? 0 }
        while let c = cur, path.count < 6 { let r = string(c, kAXRoleAttribute); if r == kAXApplicationRole { break }; if r != kAXWindowRole { let l = label(c); if !l.isEmpty { path.insert(l, at: 0) } }; cur = element(c, kAXParentAttribute) }
        return ElementPrint(role: role, label: label(e), identifier: string(e, kAXIdentifierAttribute), path: path, ordinal: ordinal) }
}

/// Windows of other apps, through Accessibility.
public final class MacWindows: WindowSystem {
    /// When set, no other app's windows are even looked at.
    let only: Set<String>?
    public init(only: [String]? = nil) { self.only = only.map(Set.init) }
    private func screens() -> [CGRect] {   // usable area in the top-left coordinates Accessibility uses
        let h = NSScreen.screens.first?.frame.height ?? 0
        return NSScreen.screens.map { let v = $0.visibleFrame; return CGRect(x: v.minX, y: h - v.maxY, width: v.width, height: v.height) } }
    private func each(_ f: (NSRunningApplication, AXUIElement) -> Void) {
        for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular && a.processIdentifier != getpid() && !a.isHidden {
            guard let id = a.bundleIdentifier, !Policy.isOffLimits(app: id), only?.contains(id) ?? true else { continue }
            let e = AXUIElementCreateApplication(a.processIdentifier); AXUIElementSetMessagingTimeout(e, 0.4)
            for w in AX.elements(e, kAXWindowsAttribute) where AX.string(w, kAXSubroleAttribute) == kAXStandardWindowSubrole && (AX.value(w, kAXMinimizedAttribute) as? Bool) != true { f(a, w) } } }
    public func windows() throws -> [WindowState] {
        guard Access.accessibility else { throw InstinctError.refused("INSTINCT needs Accessibility access to see where windows are.") }
        let s = screens(); var out: [WindowState] = []
        each { a, w in guard let f = AX.frame(w) else { return }
            let d = s.indices.max { s[$0].intersection(f).area < s[$1].intersection(f).area } ?? 0; guard s.indices.contains(d) else { return }; let v = s[d]
            out.append(WindowState(app: a.bundleIdentifier!, appName: a.localizedName ?? "App", title: AX.string(w, kAXTitleAttribute), frame: UnitRect(x: (f.minX - v.minX) / v.width, y: (f.minY - v.minY) / v.height, w: f.width / v.width, h: f.height / v.height), display: d)) }
        return out }
    public func place(app: String, index: Int, frame: UnitRect, display: Int) throws -> UnitRect {
        var mine: [AXUIElement] = []; each { a, w in if a.bundleIdentifier == app { mine.append(w) } }
        guard mine.indices.contains(index) else { throw InstinctError.notFound("That window is no longer open.") }
        let s = screens(); guard let v = s.indices.contains(display) ? s[display] : s.first else { throw InstinctError.notFound("No screen.") }
        AX.set(mine[index], CGRect(x: v.minX + frame.x * v.width, y: v.minY + frame.y * v.height, width: frame.w * v.width, height: frame.h * v.height))
        guard let f = AX.frame(mine[index]) else { throw InstinctError.refused("The window did not answer.") }
        return UnitRect(x: (f.minX - v.minX) / v.width, y: (f.minY - v.minY) / v.height, w: f.width / v.width, h: f.height / v.height) }
}
extension CGRect { var area: CGFloat { isNull ? 0 : width * height } }

/// Operates other apps by asking their elements to act, not by moving the mouse.
public final class MacDriver: UIDriver {
    private var live: [Int: AXUIElement] = [:]
    public init() {}
    private func app(_ id: String) throws -> NSRunningApplication {
        guard let a = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { throw InstinctError.notFound("\(id) is not open.") }; return a }
    public func elements(app id: String) throws -> [UINode] {
        guard Access.accessibility else { throw InstinctError.refused("INSTINCT needs Accessibility access to use other apps.") }
        guard !Access.locked else { throw InstinctError.refused("The screen is locked, so no app can be used.") }
        let e = AXUIElementCreateApplication(try app(id).processIdentifier); AXUIElementSetMessagingTimeout(e, 1); live = [:]
        var out: [UINode] = [], queue = [AX.element(e, kAXFocusedWindowAttribute), AX.element(e, kAXMenuBarAttribute)].compactMap { $0 }, i = 0
        let useful: Set<String> = ["AXButton", "AXTextField", "AXTextArea", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuItem", "AXMenuBarItem", "AXMenuButton", "AXLink", "AXComboBox", "AXSlider", "AXTab", "AXDisclosureTriangle", "AXCell", "AXSearchField"]
        var met = Set<AXUIElement>() // while the screen is locked macOS answers in circles
        while i < queue.count, i < 3000 { let x = queue[i]; i += 1; guard met.insert(x).inserted else { continue }; let r = AX.string(x, kAXRoleAttribute)
            if useful.contains(r) { let id = out.count; live[id] = x; out.append(UINode(id: id, print: AX.print(x), isSecure: AX.isSecure(x), isEnabled: (AX.value(x, kAXEnabledAttribute) as? Bool) ?? true)) }
            queue += AX.elements(x, kAXChildrenAttribute) }
        return out }
    public func value(of n: UINode, app: String) -> String? { live[n.id].flatMap { AX.value($0, kAXValueAttribute) as? String } }
    public func perform(_ a: UIAction, on n: UINode?, app id: String) throws {
        let target = try app(id)
        switch a {
        case .activate: guard target.activate() else { throw InstinctError.refused("\(target.localizedName ?? id) would not come forward.") }; usleep(250_000)
        case .press: guard let e = n.flatMap({ live[$0.id] }), AXUIElementPerformAction(e, kAXPressAction as CFString) == .success else { throw InstinctError.refused("That control did not respond.") }; usleep(120_000)
        case .enter(_, let t): guard let e = n.flatMap({ live[$0.id] }), !AX.isSecure(e) else { throw InstinctError.refused("INSTINCT never types into password fields.") }
            AXUIElementSetAttributeValue(e, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            guard AXUIElementSetAttributeValue(e, kAXValueAttribute as CFString, t as CFString) == .success else { throw InstinctError.refused("That field did not accept text.") }; usleep(60_000)
        case .key(let k):
            guard let (code, flags) = Keys.parse(k) else { throw InstinctError.refused("I do not know the shortcut \(k).") }
            // Delivered to the app the step belongs to, so it cannot land somewhere else.
            for down in [true, false] { let ev = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down); ev?.flags = flags; ev?.postToPid(target.processIdentifier) }; usleep(120_000) }
    }
}

public enum Keys {
    static let codes: [String: CGKeyCode] = ["a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "return": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "delete": 51, "escape": 53, "left": 123, "right": 124, "down": 125, "up": 126]
    static let names = Dictionary(uniqueKeysWithValues: codes.map { ($1, $0) })
    static func parse(_ s: String) -> (CGKeyCode, CGEventFlags)? {
        var f: CGEventFlags = [], k: String?
        for p in s.split(separator: "+").map(String.init) { switch p { case "cmd": f.insert(.maskCommand); case "shift": f.insert(.maskShift); case "option": f.insert(.maskAlternate); case "ctrl": f.insert(.maskControl); default: k = p } }
        return k.flatMap { codes[$0] }.map { ($0, f) } }
    static func name(_ e: NSEvent) -> String? {
        guard let n = names[CGKeyCode(e.keyCode)] else { return nil }; let m = e.modifierFlags; var p: [String] = []
        if m.contains(.control) { p.append("ctrl") }; if m.contains(.option) { p.append("option") }; if m.contains(.shift) { p.append("shift") }; if m.contains(.command) { p.append("cmd") }
        return (p + [n]).joined(separator: "+") }
}

/// Watches clicks and shortcuts, only between "start" and "stop", only in ordinary apps.
/// Individual keystrokes are never recorded: when a field loses focus its final text is read, unless it is secure.
public final class StepRecorder {
    public private(set) var events: [UIEvent] = []
    public var onEvent: ((UIEvent) -> Void)?
    private var monitors: [Any] = [], field: (AXUIElement, String, String)?, lastApp = ""
    public init() {}
    public func start() throws {
        guard Access.accessibility else { throw InstinctError.refused("INSTINCT needs Accessibility access to follow what you do in an app.") }
        events = []; field = nil; lastApp = ""
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in self?.click() }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in self?.key(e) }) { monitors.append(m) }
    }
    public func stop() -> [UIEvent] { settle(); monitors.forEach(NSEvent.removeMonitor); monitors = []; return events }
    private var front: String? { NSWorkspace.shared.frontmostApplication?.bundleIdentifier.flatMap { Policy.isOffLimits(app: $0) || $0 == Bundle.main.bundleIdentifier ? nil : $0 } }
    private func add(_ a: UIAction, _ app: String) {
        if app != lastApp { lastApp = app; let e = UIEvent(app: app, action: .activate(app)); events.append(e); onEvent?(e) }
        let e = UIEvent(app: app, action: a); events.append(e); onEvent?(e) }
    private func focused() -> AXUIElement? {
        guard let p = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let a = AXUIElementCreateApplication(p); AXUIElementSetMessagingTimeout(a, 0.2); return AX.element(a, kAXFocusedUIElementAttribute) }
    /// Reads the field that was being edited, now that editing has moved on.
    private func settle() {
        guard let (e, app, before) = field else { return }; field = nil
        guard !AX.isSecure(e), let t = AX.value(e, kAXValueAttribute) as? String, t != before, t.count <= 500 else { return }
        let p = AX.print(e); if case .forbidden = Policy.judge(.enter(p, t), app: app) { return }; add(.enter(p, t), app) }
    private func watch() {
        guard let app = front, let e = focused(), ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(AX.string(e, kAXRoleAttribute)), !AX.isSecure(e) else { return }
        if let f = field, CFEqual(f.0, e) { return }; settle(); field = (e, app, (AX.value(e, kAXValueAttribute) as? String) ?? "") }
    private func click() {
        guard let app = front else { settle(); return }
        let h = NSScreen.screens.first?.frame.height ?? 0, p = NSEvent.mouseLocation; var hit: AXUIElement?
        let sys = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(sys, 0.2)
        settle()
        if AXUIElementCopyElementAtPosition(sys, Float(p.x), Float(h - p.y), &hit) == .success, let e = hit, !AX.isSecure(e) {
            let pr = AX.print(e); if ["AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuItem", "AXMenuBarItem", "AXMenuButton", "AXLink", "AXTab"].contains(pr.role) { add(.press(pr), app) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.watch() } }
    private func key(_ e: NSEvent) {
        guard let app = front else { return }
        if e.modifierFlags.intersection([.command, .control]).isEmpty { if e.keyCode == 48 || e.keyCode == 36 { settle(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.watch() } } else { watch() }; return }
        settle(); if let k = Keys.name(e) { add(.key(k), app) } }
}
