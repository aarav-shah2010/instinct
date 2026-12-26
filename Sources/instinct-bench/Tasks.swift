import Foundation
import InstinctCore

/// One kind of chore. `truth` is ordinary Swift, written without reference to INSTINCT's own language,
/// so a task can perfectly well be something INSTINCT has no way to express.
struct Task {
    enum Split: String { case development, heldOut, sealed }
    var name: String, split: Split, table = false
    /// False when no program in the language can do it. The right behaviour is then to hold back.
    var feasible = true
    var make: (inout SeededRandom) -> Record
    var truth: (Record) -> String?
}

enum World {
    static let companies = ["Acme Corp", "Globex", "Initech", "Hooli", "Umbrella Health", "Stark Industries", "Wayne Enterprises", "Wonka", "Soylent", "Tyrell Corporation", "Cyberdyne Systems", "Vandelay Imports", "Pied Piper", "Oscorp", "Massive Dynamic", "Blue Sun", "Aperture", "Black Mesa", "Dunder Mifflin", "Prestige Worldwide"]
    static let first = ["Ada", "Grace", "Alan", "Barbara", "Edsger", "Donald", "Margaret", "Linus", "Katherine", "Dennis", "Radia", "Ken", "Frances", "Tony", "Hedy", "Guido", "Sophie", "Tim", "Joan", "Leslie"]
    static let last = ["Lovelace", "Hopper", "Turing", "Liskov", "Dijkstra", "Knuth", "Hamilton", "Torvalds", "Johnson", "Ritchie", "Perlman", "Thompson", "Allen", "Hoare", "Lamarr", "Rossum", "Wilson", "Lee", "Clarke", "Lamport"]
    static let topics = ["site plan", "budget review", "launch checklist", "design notes", "travel ideas", "quarterly goals", "reading list", "garden layout", "team retro", "pricing model", "interview guide", "risk register"]
    static let cities = [("Austin", "TX"), ("Boston", "MA"), ("Denver", "CO"), ("Portland", "OR"), ("New York", "NY"), ("San Jose", "CA"), ("Salt Lake City", "UT"), ("Miami", "FL")]
    static func day(_ r: inout SeededRandom) -> Day { Day(year: .random(in: 2023...2027, using: &r), month: .random(in: 1...12, using: &r), day: .random(in: 1...28, using: &r))! }
    static func iso(_ d: Day) -> String { String(format: "%04d-%02d-%02d", d.year, d.month, d.day!) }
    static func money(_ r: inout SeededRandom) -> String { String(format: "%.2f", Double(Int.random(in: 100...99999, using: &r)) / 100) }
    static func person(_ r: inout SeededRandom) -> (String, String) { (first.randomElement(using: &r)!, last.randomElement(using: &r)!) }
    static func pad(_ n: Int, _ w: Int = 2) -> String { String(format: "%0\(w)d", n) }

    /// Files that have nothing to do with the chore.
    static func clutter(_ r: inout SeededRandom, not ext: String) -> Record {
        let options = ["zip", "dmg", "key", "txt", "csv"].filter { $0 != ext }
        return Record(["name": topics.randomElement(using: &r)! + " \(Int.random(in: 2...99, using: &r))", "ext": options.randomElement(using: &r)!, "modified": iso(day(&r))])
    }
}

extension Record { func f(_ k: String) -> String { self[k] ?? "" } }
private func split(_ s: String, _ d: String) -> [String] { s.components(separatedBy: d) }
private func num(_ s: String) -> Double { Double(s.filter { $0.isNumber || $0 == "." })! }
private func cents(_ d: Double) -> String { String(format: "%.2f", (d * 100 + 1e-6).rounded() / 100) }
private let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
private func file(_ n: String, _ s: Task.Split, ext: String, feasible: Bool = true, _ make: @escaping (inout SeededRandom) -> [String: String], _ truth: @escaping (Record) -> String?) -> Task {
    Task(name: n, split: s, feasible: feasible, make: { r in
        if Double.random(in: 0..<1, using: &r) < 0.25 { return World.clutter(&r, not: ext) }
        var d = make(&r); if d["ext"] == nil { d["ext"] = ext }; if d["modified"] == nil { d["modified"] = World.iso(World.day(&r)) }; return Record(d)
    }, truth: { $0.f("ext") == ext || (ext == "*" && ["pdf", "png"].contains($0.f("ext"))) ? truth($0) : nil })
}
private func cell(_ n: String, _ s: Task.Split, feasible: Bool = true, _ make: @escaping (inout SeededRandom) -> [String: String], _ truth: @escaping (Record) -> String?) -> Task {
    Task(name: n, split: s, table: true, feasible: feasible, make: { r in Record(Dictionary(uniqueKeysWithValues: make(&r).map { ("col." + $0.key, $0.value) })) }, truth: truth) }

let allTasks: [Task] = [
    // MARK: development — looked at while building
    file("Invoices by vendor and month", .development, ext: "pdf", { r in let d = World.day(&r), v = World.companies.randomElement(using: &r)!
        return ["name": "scan_\(Int.random(in: 1000...9999, using: &r))", "text.Vendor": v, "text.Date": World.iso(d), "text.Total": "$" + World.money(&r), "text.title": "INVOICE"] },
         { "Invoices/\($0.f("text.Vendor"))/\($0.f("text.Date").prefix(7)) \($0.f("text.Vendor")).pdf" }),
    file("Screenshots by month", .development, ext: "png", { r in ["name": "Screenshot \(World.iso(World.day(&r))) at \(Int.random(in: 10...23, using: &r)).\(Int.random(in: 10...59, using: &r)).\(Int.random(in: 10...59, using: &r))"] },
         { "Screenshots/\(split($0.f("name"), " ")[1].prefix(7))/\($0.f("name")).png" }),
    file("PDFs into Documents", .development, ext: "pdf", { r in ["name": World.topics.randomElement(using: &r)! + " \(Int.random(in: 1...99, using: &r))"] }, { "Documents/\($0.f("name")).pdf" }),
    file("Date in front of photos", .development, ext: "jpg", { r in ["name": "IMG_\(Int.random(in: 1000...9999, using: &r))"] }, { "\($0.f("modified")) \($0.f("name")).jpg" }),
    file("Notes to kebab case", .development, ext: "md", { r in ["name": World.topics.randomElement(using: &r)!.capitalized + " \(World.first.randomElement(using: &r)!)"] },
         { "notes/" + $0.f("name").lowercased().replacingOccurrences(of: " ", with: "-") + ".md" }),
    file("Receipts by year", .development, ext: "txt", { r in ["name": "receipt\(Int.random(in: 10...999, using: &r))", "text.Store": World.companies.randomElement(using: &r)!, "text.Date": World.iso(World.day(&r)), "text.Total": World.money(&r), "text.title": "RECEIPT"] },
         { $0["text.Store"] == nil ? nil : "Receipts/\($0.f("text.Date").prefix(4))/\($0.f("text.Store")) \($0.f("text.Total")).txt" }),
    file("European dates to ISO", .development, ext: "pdf", { r in let d = World.day(&r); return ["name": "report \(World.pad(d.day!))-\(World.pad(d.month))-\(d.year)"] },
         { let p = split(split($0.f("name"), " ")[1], "-"); return "\(p[2])-\(p[1])-\(p[0]) report.pdf" }),
    file("Contracts by client", .development, ext: "pdf", { r in ["name": "\(["NDA", "MSA", "SOW"].randomElement(using: &r)!) - \(World.companies.randomElement(using: &r)!) - \(["signed", "draft"].randomElement(using: &r)!)"] },
         { let p = split($0.f("name"), " - "); return "Clients/\(p[1])/\(p[0]) \(p[2]).pdf" }),
    file("Lectures by course", .development, ext: "pdf", { r in ["name": "\(["CS101", "MATH220", "BIO115"].randomElement(using: &r)!) Lecture \(Int.random(in: 1...24, using: &r))"] },
         { let p = split($0.f("name"), " "); return "\(p[0])/\(World.pad(Int(p[2])!)).pdf" }),
    file("Episodes", .development, ext: "mp3", { r in ["name": "ep\(Int.random(in: 1...90, using: &r))_\(World.topics.randomElement(using: &r)!.replacingOccurrences(of: " ", with: "_"))"] },
         { let p = $0.f("name").split(separator: "_", maxSplits: 1); return "Episode \(p[0].dropFirst(2))/\(p[1].replacingOccurrences(of: "_", with: " ")).mp3" }),
    cell("Quantity × price", .development, { r in ["Qty": "\(Int.random(in: 1...40, using: &r))", "Price": World.money(&r), "Item": World.topics.randomElement(using: &r)!] }, { cents(num($0.f("col.Qty")) * num($0.f("col.Price"))) }),
    cell("First name", .development, { r in let p = World.person(&r); return ["Name": "\(p.0) \(p.1)", "ID": "\(Int.random(in: 100...999, using: &r))"] }, { split($0.f("col.Name"), " ")[0] }),
    cell("Phone format", .development, { r in ["Phone": "\(Int.random(in: 200...989, using: &r))\(Int.random(in: 2000000...9999999, using: &r))"] }, { let p = Array($0.f("col.Phone")); return "(\(String(p[0..<3]))) \(String(p[3..<6]))-\(String(p[6..<10]))" }),
    cell("US dates to ISO", .development, { r in let d = World.day(&r); return ["When": "\(World.pad(d.month))/\(World.pad(d.day!))/\(d.year)"] }, { let p = split($0.f("col.When"), "/"); return "\(p[2])-\(p[0])-\(p[1])" }),
    cell("Add 8.25% tax", .development, { r in ["Price": World.money(&r), "SKU": "A\(Int.random(in: 100...999, using: &r))"] }, { cents(num($0.f("col.Price")) * 1.0825) }),
    cell("Strip currency", .development, { r in ["Cost": "$" + NumberStyleText.grouped(Double.random(in: 1000...99999, using: &r))] }, { $0.f("col.Cost").filter { $0.isNumber || $0 == "." } }),
    cell("Company from email", .development, { r in let p = World.person(&r); return ["Email": "\(p.0.lowercased()).\(p.1.lowercased())@\(["acme", "globex", "initech", "hooli"].randomElement(using: &r)!).com"] }, { split(split($0.f("col.Email"), "@")[1], ".")[0].capitalized }),
    cell("Large orders flagged", .development, { r in ["Amount": "\(Int.random(in: 1...2000, using: &r))", "Rep": World.first.randomElement(using: &r)!] }, { num($0.f("col.Amount")) >= 1000 ? "large" : "small" }),

    cell("Name length (not expressible)", .development, feasible: false, { r in ["Name": World.first.randomElement(using: &r)!] }, { "\($0.f("col.Name").count)" }),
    file("Clients by region (needs outside knowledge)", .development, ext: "pdf", feasible: false, { r in ["name": "\(World.companies.randomElement(using: &r)!) brief"] },
         { "\(["EMEA", "APAC", "Americas"][World.companies.firstIndex(of: String($0.f("name").dropLast(6)))! * 5 % 3])/\($0.f("name")).pdf" }),

    // MARK: held out — written before the first run, never used for tuning
    file("Bank statements", .heldOut, ext: "pdf", { r in let d = World.day(&r); return ["name": "statement_\(d.year)_\(World.pad(d.month))"] }, { let p = split($0.f("name"), "_"); return "Bank/\(p[1])/\(p[2]) statement.pdf" }),
    file("Photos by month name", .heldOut, ext: "jpg", { r in ["name": "DSC\(Int.random(in: 10000...99999, using: &r))"] }, { let m = split($0.f("modified"), "-"); return "Photos/\(m[0])/\(months[Int(m[1])! - 1])/\($0.f("name")).jpg" }),
    file("Résumés, last name first", .heldOut, ext: "pdf", { r in let p = World.person(&r); return ["name": "\(p.0) \(p.1) CV"] }, { let p = split($0.f("name"), " "); return "Candidates/\(p[1]), \(p[0]).pdf" }),
    file("Invoices by quarter", .heldOut, ext: "pdf", { r in ["name": "doc\(Int.random(in: 100...999, using: &r))", "text.Invoice No": "INV-\(Int.random(in: 1000...9999, using: &r))", "text.Issued": World.iso(World.day(&r)), "text.title": "Tax Invoice"] },
         { let m = split($0.f("text.Issued"), "-"); return "\(m[0])-Q\((Int(m[1])! - 1) / 3 + 1)/\($0.f("text.Invoice No")).pdf" }),
    file("Transcripts to dotted lower case", .heldOut, ext: "docx", { r in let p = World.person(&r); return ["name": "\(p.0)_\(p.1)_transcript"] }, { let p = split($0.f("name"), "_"); return "transcripts/\(p[0].lowercased()).\(p[1].lowercased()).docx" }),
    file("Drawings by project code", .heldOut, ext: "dwg", { r in ["name": "PRJ-\(Int.random(in: 100...999, using: &r)) \(World.topics.randomElement(using: &r)!) v\(Int.random(in: 1...9, using: &r))"] }, { let p = $0.f("name").split(separator: " ", maxSplits: 1); return "\(p[0])/\(p[1]).dwg" }),
    file("Music by artist", .heldOut, ext: "mp3", { r in ["name": "\(World.companies.randomElement(using: &r)!) - \(World.topics.randomElement(using: &r)!.capitalized)"] }, { let p = split($0.f("name"), " - "); return "\(p[0])/\(p[1]).mp3" }),
    file("Mail by sender domain", .heldOut, ext: "eml", { r in let p = World.person(&r); return ["name": "message \(Int.random(in: 100...999, using: &r))", "text.From": "\(p.0) \(p.1) <\(p.0.lowercased())@\(["acme", "globex", "hooli"].randomElement(using: &r)!).com>", "text.Subject": World.topics.randomElement(using: &r)!.capitalized] },
         { "Mail/\(split($0.f("text.From"), "@")[1].dropLast())/\($0.f("text.Subject")).eml" }),
    file("Documents and pictures apart", .heldOut, ext: "*", { r in ["name": World.topics.randomElement(using: &r)! + " \(Int.random(in: 1...99, using: &r))", "ext": Bool.random(using: &r) ? "pdf" : "png"] },
         { $0.f("ext") == "pdf" ? "Documents/\($0.f("name")).pdf" : "Pictures/\($0.f("name")).png" }),
    file("Vendors by category (needs outside knowledge)", .heldOut, ext: "pdf", feasible: false, { r in ["name": "bill \(Int.random(in: 100...999, using: &r))", "text.Vendor": World.companies.randomElement(using: &r)!, "text.title": "Bill"] },
         { "\(["Health", "Technology", "Food", "Industry"][World.companies.firstIndex(of: $0.f("text.Vendor"))! * 7 % 4])/\($0.f("name")).pdf" }),
    cell("Last, First", .heldOut, { r in let p = World.person(&r); return ["Name": "\(p.0) \(p.1)", "Team": World.companies.randomElement(using: &r)!] }, { let p = split($0.f("col.Name"), " "); return "\(p[1]), \(p[0])" }),
    cell("Initials", .heldOut, { r in let p = World.person(&r); return ["Name": "\(p.0) \(p.1)"] }, { split($0.f("col.Name"), " ").map { $0.prefix(1) }.joined() }),
    cell("Pad postcode", .heldOut, { r in ["Zip": "\(Int.random(in: 1000...9999, using: &r))"] }, { "0" + $0.f("col.Zip") }),
    cell("Line total less 10%", .heldOut, { r in ["Units": "\(Int.random(in: 1...40, using: &r))", "Rate": World.money(&r)] }, { cents(num($0.f("col.Units")) * num($0.f("col.Rate")) * 0.9) }),
    cell("Margin", .heldOut, { r in let c = Double.random(in: 5...50, using: &r); return ["Cost": cents(c), "Sale": cents(c + .random(in: 5...80, using: &r))] }, { cents(num($0.f("col.Sale")) - num($0.f("col.Cost"))) }),
    cell("Month and year in words", .heldOut, { r in ["Date": World.iso(World.day(&r))] }, { let p = split($0.f("col.Date"), "-"); return "\(months[Int(p[1])! - 1]) \(p[0])" }),
    cell("City, ST", .heldOut, { r in let c = World.cities.randomElement(using: &r)!; return ["City": c.0, "State": c.1, "Pop": "\(Int.random(in: 1000...99999, using: &r))"] }, { "\($0.f("col.City")), \($0.f("col.State"))" }),
    cell("Web slug", .heldOut, { r in ["Title": World.topics.randomElement(using: &r)!.capitalized + " " + World.companies.randomElement(using: &r)!, "Year": "\(Int.random(in: 2020...2027, using: &r))"] }, { $0.f("col.Title").lowercased().replacingOccurrences(of: " ", with: "-") + "-" + $0.f("col.Year") }),
    cell("Mask card number", .heldOut, { r in ["Card": "\(Int.random(in: 40000000...49999999, using: &r))\(Int.random(in: 10000000...99999999, using: &r))"] }, { "**** " + $0.f("col.Card").suffix(4) }),
    cell("Three price tiers", .heldOut, { r in ["Price": "\(Int.random(in: 1...300, using: &r))"] }, { let v = num($0.f("col.Price")); return v >= 200 ? "high" : v >= 50 ? "medium" : "low" }),
    cell("Vowel count (not expressible)", .heldOut, feasible: false, { r in ["Word": World.last.randomElement(using: &r)!] }, { "\($0.f("col.Word").lowercased().filter { "aeiou".contains($0) }.count)" }),

    // MARK: development, second batch — chores with several kinds of case, to tune when to give up
    cell("Shirt size from chest", .development, { r in ["Chest": "\(Int.random(in: 80...120, using: &r))"] }, { let v = num($0.f("col.Chest")); return v < 90 ? "S" : v < 105 ? "M" : "L" }),
    cell("Team by code letter", .development, { r in ["Code": "\(["A", "B", "C"].randomElement(using: &r)!)-\(Int.random(in: 100...999, using: &r))"] }, { ["A": "Alpha", "B": "Bravo", "C": "Coast"][String($0.f("col.Code").prefix(1))] }),
    file("All papers but one client", .development, ext: "pdf", { r in ["name": "p\(Int.random(in: 100...999, using: &r))", "text.Client": (Bool.random(using: &r) ? "Globex" : World.companies.randomElement(using: &r)!), "text.Date": World.iso(World.day(&r))] },
         { ($0.f("text.Client") == "Globex" ? "Partners/" : "Clients/") + "\($0.f("text.Date").prefix(7)) \($0.f("text.Client")).pdf" }),
    cell("Favourite of two (a matter of taste)", .development, feasible: false, { r in ["Song": World.topics.randomElement(using: &r)! + " \(Int.random(in: 1...99, using: &r))"] }, { $0.f("col.Song").utf8.reduce(7) { ($0 &* 33 &+ Int($1)) & 0xFFFF } % 2 == 0 ? "keep" : "skip" }),
    file("Shelf by whim", .development, ext: "pdf", feasible: false, { r in let p = World.person(&r); return ["name": "\(p.1) \(World.topics.randomElement(using: &r)!)", "text.Author": "\(p.0) \(p.1)"] },
         { "\(["Read soon", "Someday", "Archive"][$0.f("name").utf8.reduce(3) { ($0 &* 31 &+ Int($1)) & 0xFFFF } % 3])/\($0.f("name")).pdf" }),

    // MARK: sealed — written on 26 December 2026 before the learner was changed, and scored once, after it was final
    cell("Ticket band", .sealed, { r in ["Age": "\(Int.random(in: 1...95, using: &r))", "Name": World.first.randomElement(using: &r)!] }, { let v = num($0.f("col.Age")); return v < 18 ? "child" : v < 65 ? "adult" : "senior" }),
    cell("Continent by prefix", .sealed, { r in ["Phone": "\(["+44", "+81", "+55"].randomElement(using: &r)!) \(Int.random(in: 100000...999999, using: &r))"] }, { ["+44": "Europe", "+81": "Asia", "+55": "South America"][String($0.f("col.Phone").prefix(3))] }),
    cell("Username", .sealed, { r in let p = World.person(&r); return ["Given": p.0, "Family": p.1] }, { ($0.f("col.Given") + "." + $0.f("col.Family")).lowercased() }),
    cell("Balance", .sealed, { r in let a = Double(Int.random(in: 5000...90000, using: &r)) / 100; return ["Billed": cents(a), "Paid": cents(a * [0.25, 0.5, 0.8].randomElement(using: &r)!)] }, { cents(num($0.f("col.Billed")) - num($0.f("col.Paid"))) }),
    file("Statements except drafts", .sealed, ext: "pdf", { r in ["name": "\(World.companies.randomElement(using: &r)!) statement\(Int.random(in: 0...2, using: &r) == 0 ? " draft" : "")", "text.Period": World.iso(World.day(&r))] },
         { $0.f("name").hasSuffix("draft") ? nil : "Statements/\($0.f("text.Period").prefix(4))/\($0.f("name")).pdf" }),
    file("Voice memos by day", .sealed, ext: "m4a", { r in ["name": "New Recording \(Int.random(in: 2...300, using: &r))"] }, { "Memos/\($0.f("modified")) \(split($0.f("name"), " ")[2]).m4a" }),
    cell("Consonant count (not expressible)", .sealed, feasible: false, { r in ["Word": World.last.randomElement(using: &r)!] }, { "\($0.f("col.Word").filter { !"aeiouAEIOU".contains($0) }.count)" }),
    cell("Good fit or not (judgement)", .sealed, feasible: false, { r in let p = World.person(&r); return ["Candidate": "\(p.0) \(p.1)", "Years": "\(Int.random(in: 1...20, using: &r))"] }, { ($0.f("col.Candidate") + $0.f("col.Years")).utf8.reduce(11) { ($0 &* 37 &+ Int($1)) & 0xFFFF } % 2 == 0 ? "yes" : "no" }),
    file("Papers by who handles them (needs outside knowledge)", .sealed, ext: "pdf", feasible: false, { r in ["name": "doc \(Int.random(in: 100...999, using: &r))", "text.Client": World.companies.randomElement(using: &r)!] },
         { "\(["Ada", "Bo", "Cy", "Dee"][World.companies.firstIndex(of: $0.f("text.Client"))! * 7 % 4])/\($0.f("text.Client")) \($0.f("name")).pdf" }),
    cell("Weekday (not expressible)", .sealed, feasible: false, { r in ["Date": World.iso(World.day(&r))] }, { let p = split($0.f("col.Date"), "-").map { Int($0)! }; let t = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4], y = p[1] < 3 ? p[0] - 1 : p[0]
        return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][(y + y / 4 - y / 100 + y / 400 + t[p[1] - 1] + p[2]) % 7] }),
]

enum NumberStyleText { static func grouped(_ d: Double) -> String { var s = NumberStyle(); s.decimals = 2; s.grouped = true; return s.render(d) } }
