import AppKit
import ApplicationServices
import AVFoundation
import Speech
import Security

/// macOS permissions. Nothing here is requested until the feature that needs it is used.
public enum Access {
    public static var accessibility: Bool { AXIsProcessTrusted() }
    /// macOS hides every app's controls while the screen is locked.
    public static var locked: Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }
    /// Shows the system prompt that leads to Settings.
    public static func askForAccessibility() { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
    public static func openSettings(_ pane: String) { if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") { NSWorkspace.shared.open(u) } }
}

/// API keys live in the login keychain and nowhere else.
public enum Keychain {
    static func query(_ a: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.instinct.provider", kSecAttrAccount as String: a] }
    public static func set(_ v: String, _ a: String) {
        SecItemDelete(query(a) as CFDictionary); guard !v.isEmpty else { return }
        var q = query(a); q[kSecValueData as String] = Data(v.utf8); q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly; SecItemAdd(q as CFDictionary, nil) }
    public static func get(_ a: String) -> String? {
        var q = query(a); q[kSecReturnData as String] = true; var o: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &o) == errSecSuccess ? (o as? Data).map { String(decoding: $0, as: UTF8.self) } : nil }
}
