import AppKit

// A small address book. `--shuffle` lays the same controls out differently, as an app update would.
final class Book: NSObject, NSApplicationDelegate {
    let name = NSTextField(), company = NSTextField(), secret = NSSecureTextField(), list = NSTextField(labelWithString: "Nobody yet"), w = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 460, height: 320), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    var people: [String] = []
    @objc func add() { people.append("\(name.stringValue), \(company.stringValue)"); list.stringValue = people.joined(separator: "; "); list.setAccessibilityValue(list.stringValue); name.stringValue = ""; company.stringValue = "" }
    @objc func nothing() {}
    func applicationDidFinishLaunching(_ n: Notification) {
        let shuffle = CommandLine.arguments.contains("--shuffle")
        for (f, l) in [(name, "Name"), (company, "Company"), (secret as NSTextField, "Password")] { f.placeholderString = l; f.setAccessibilityLabel(l) }
        let add = NSButton(title: "Add", target: self, action: #selector(add)), cancel = NSButton(title: "Cancel", target: self, action: #selector(nothing)); list.setAccessibilityIdentifier("people")
        let s = NSStackView(views: shuffle ? [cancel, company, secret, add, name, list] : [name, company, secret, add, cancel, list]); s.orientation = .vertical; s.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        w.title = "Instinct test app"; w.contentView = s; w.orderFront(nil) }
}
let b = Book(); NSApplication.shared.delegate = b; NSApp.setActivationPolicy(.regular)
DispatchQueue.main.asyncAfter(deadline: .now() + 45) { exit(0) }   // never left behind
NSApp.run()
