import Foundation
import CoreGraphics
import CoreText

/// A folder of made-up documents to learn on. Everything in it is invented, and nothing outside it is touched.
public enum Practice {
    public struct Document: Sendable { public var name: String, lines: [String]; public init(name: String, lines: [String]) { self.name = name; self.lines = lines } }

    static func invoice(_ n: String, _ who: String, _ date: String, _ total: String) -> Document {
        .init(name: n, lines: ["Invoice", "From: \(who)", "Date: \(date)", "Total: \(total)", "Thank you for your business."]) }

    /// The first batch is for teaching and the first run. The second arrives later, to show the skill meeting files it has never seen.
    public static let documents: [Document] = [
        invoice("scan_0231.pdf", "Northwind Paper", "2026-03-14", "$1,240.00"),
        invoice("Document (3).pdf", "Halden Studio", "2026-04-02", "$310.50"),
        invoice("IMG-20260418.pdf", "Fjord Hosting", "2026-04-18", "$49.00"),
        .init(name: "boarding-pass.pdf", lines: ["Boarding pass", "Passenger: R. Okafor", "Seat: 14C"]),
        invoice("final_v2 (1).pdf", "Marigold Catering", "2025-12-30", "$2,015.75"),
        invoice("scan_0232.pdf", "Halden Studio", "2026-05-06", "$290.00"),
        invoice("att00017.pdf", "Osprey Couriers", "2026-05-21", "$88.20"),
        .init(name: "Lease signed.pdf", lines: ["Lease agreement", "Tenant: R. Okafor", "Start: 2026-02-01"]),
        invoice("download.pdf", "Fjord Hosting", "2026-06-18", "$49.00"),
        invoice("scan_0240.pdf", "Pilar & Sons", "2026-06-25", "$5,400.00"),
        .init(name: "recipe lentil soup.pdf", lines: ["Lentil soup", "Serves: 4", "Red lentils, cumin, lemon."]),
        invoice("New Doc 7.pdf", "Northwind Paper", "2026-07-01", "$830.00"),
    ]
    public static let later: [Document] = [
        invoice("scan_0251.pdf", "Quill Legal", "2026-08-09", "$1,900.00"), invoice("untitled.pdf", "Osprey Couriers", "2026-08-11", "$42.10"),
        .init(name: "Lease addendum.pdf", lines: ["Lease agreement", "Tenant: R. Okafor", "Start: 2026-08-01"]), invoice("Scan 9 Sept.pdf", "Halden Studio", "2026-09-09", "$305.00"),
        invoice("att00031.pdf", "Bright Harbour Dental", "2026-10-02", "$120.00"),
    ]
    public static let table = """
    Client,Contact,Signed,Hours,Rate
    northwind paper,"Lindqvist, Maja",14/03/2026,12,95
    HALDEN STUDIO,"Okafor, Remi",02/04/2026,7.5,110
    Fjord hosting,"Haugen, Sven",18/04/2026,3,95
    marigold catering,"Price, Dana",30/12/2025,21,80
    osprey couriers,"Amari, Lior",21/05/2026,4,95
    PILAR & SONS,"Reyes, Pilar",25/06/2026,40,120
    quill legal,"Whitcombe, Ash",09/08/2026,16,150
    bright harbour dental,"Osei, Nana",02/10/2026,9,110

    """

    public static func write(_ d: [Document], to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for x in d { let u = folder.appendingPathComponent(x.name); if !FileManager.default.fileExists(atPath: u.path) { try pdf(x.lines).write(to: u, options: .withoutOverwriting) } }
    }
    /// A fresh folder each time, inside INSTINCT's own storage.
    public static func folder(in home: URL) throws -> URL {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        var u = home.appendingPathComponent("Practice/\(f.string(from: Date()))/Inbox"), n = 2
        while FileManager.default.fileExists(atPath: u.path) { u = home.appendingPathComponent("Practice/\(f.string(from: Date())) \(n)/Inbox"); n += 1 }
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u.real
    }

    static func pdf(_ lines: [String]) throws -> Data {
        let d = NSMutableData(); var box = CGRect(x: 0, y: 0, width: 420, height: 595)
        guard let c = CGDataConsumer(data: d), let g = CGContext(consumer: c, mediaBox: &box, nil) else { throw InstinctError.unreadable("Could not make a practice document.") }
        g.beginPDFPage(nil)
        for (i, l) in lines.enumerated() {
            let font = CTFontCreateWithName("Helvetica" as CFString, i == 0 ? 26 : 13, nil)
            let s = CFAttributedStringCreate(nil, l as CFString, [kCTFontAttributeName: font] as CFDictionary)!
            g.textPosition = CGPoint(x: 48, y: i == 0 ? 510 : 480 - CGFloat(i) * 24); CTLineDraw(CTLineCreateWithAttributedString(s), g) }
        g.endPDFPage(); g.closePDF(); return d as Data
    }
}
