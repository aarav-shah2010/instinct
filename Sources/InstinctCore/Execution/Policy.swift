import Foundation

/// The fixed limits. Nothing learned, configured or suggested by a model can loosen them.
public enum Policy {
    public enum Verdict: Hashable, Sendable {
        case allowed
        /// Needs a yes for this run, every run.
        case confirm(String)
        /// Never automated.
        case forbidden(String)
    }

    static let money = ["buy", "purchase", "pay", "checkout", "order", "subscribe", "donate", "transfer", "bid",
                        "kaufen", "bezahlen", "bestellen", "überweisen", "acheter", "payer", "commander", "virement", "comprar", "pagar", "transferir", "acquista", "paga", "ordina", "kopen", "betalen", "bestel"]
    static let outward = ["send", "post", "publish", "share", "submit", "reply", "forward", "tweet", "invite", "call", "comment", "upload",
                          "senden", "absenden", "teilen", "veröffentlichen", "antworten", "envoyer", "publier", "partager", "répondre", "enviar", "publicar", "compartir", "responder", "invia", "pubblica", "condividi", "rispondi", "verzenden", "versturen", "delen"]
    static let destructive = ["delete", "erase", "remove", "trash", "discard", "reset", "format", "empty", "uninstall", "overwrite", "wipe",
                              "löschen", "entfernen", "verwerfen", "supprimer", "effacer", "eliminar", "borrar", "excluir", "apagar", "elimina", "cancella", "verwijderen", "wissen"]
    /// Agreeing to something in the person's name.
    static let binding = ["accept", "agree", "sign", "consent", "akzeptieren", "zustimmen", "unterschreiben", "accepter", "signer", "aceptar", "aceitar", "firmar", "assinar", "accetta", "firma", "accepteren", "ondertekenen"]
    static let security = ["password", "passcode", "allow", "authorize", "authorise", "grant", "unlock", "keychain", "permission", "permissions", "firewall", "filevault", "2fa", "otp", "cvv", "ssn"]
    static let systemApps: Set<String> = ["com.apple.systempreferences", "com.apple.keychainaccess", "com.apple.Passwords",
                                          "com.apple.SecurityAgent", "com.apple.LocalAuthentication.UIAgent"]
    static let passwordManagers = ["1password", "bitwarden", "lastpass", "dashlane", "keepass"]

    /// Apps whose interface is never observed or operated.
    public static func isOffLimits(app: String) -> Bool {
        systemApps.contains(app) || passwordManagers.contains { app.lowercased().contains($0) }
    }

    public static func judge(_ action: UIAction, app: String, secure: Bool = false) -> Verdict {
        if isOffLimits(app: app) { return .forbidden("INSTINCT does not operate system security or password apps.") }
        if secure { return .forbidden("INSTINCT never types into password fields.") }
        switch action {
        case .press(let e), .enter(let e, _):
            let words = Set(Text.words(([e.label, e.identifier] + e.path.suffix(1)).joined(separator: " ").lowercased()))
            let own = Set(Text.words((e.label + " " + e.identifier).lowercased()))
            func hit(_ l: [String], _ s: Set<String>) -> String? { l.first(where: s.contains) }
            if case .enter = action, let w = hit(security, own) { return .forbidden("“\(w)” looks like a credential.") }
            if case .press = action {
                if let w = hit(money, own) { return .confirm("This looks like it spends money (“\(w)”).") }
                if let w = hit(security, own) { return .confirm("This looks like a security change (“\(w)”).") }
                if let w = hit(binding, own) { return .confirm("This may agree to something in your name (“\(w)”).") }
                if let w = hit(destructive, words) { return .confirm("This may destroy something (“\(w)”).") }
                if let w = hit(outward, own) { return .confirm("This sends something to other people (“\(w)”).") }
            }
            return .allowed
        case .key(let k):
            let destructiveKeys: Set<String> = ["cmd+delete", "cmd+shift+delete", "cmd+option+shift+delete"]
            if destructiveKeys.contains(k) { return .confirm("This shortcut may delete something.") }
            if k == "cmd+return" || k == "cmd+enter" || k == "cmd+shift+d" { return .confirm("This shortcut often sends a message.") }
            return .allowed
        case .activate: return .allowed
        }
    }
}
