import Foundation
#if canImport(PDFKit)
import PDFKit
#endif
#if canImport(Vision)
import Vision
#endif

public struct FileEntry: Codable, Hashable, Sendable {
    /// Path relative to the root.
    public var path: String
    public var inode: UInt64
    public var size: Int64
    public var modified: Date
    public var folder: String { (path as NSString).deletingLastPathComponent }
    public var name: String { (path as NSString).lastPathComponent }
}

/// Reads one folder the user picked. Nothing here watches anything: a snapshot is taken when teaching
/// starts and another when it ends.
public struct FileScanner: Sendable {
    public var root: URL
    public var limit = 5000, depth = 6
    public init(_ root: URL) { self.root = root.real }

    public func scan() throws -> [FileEntry] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            throw InstinctError.unreadable("I cannot read \(root.path).")
        }
        var out: [FileEntry] = []
        let base = root.path + "/"
        for case let u as URL in e {
            let v = try? u.resourceValues(forKeys: keys)
            if e.level > depth { e.skipDescendants(); continue }
            if v?.isSymbolicLink == true || (v?.isDirectory == true && v?.isPackage != true) { continue }
            var st = stat()
            guard lstat(u.path, &st) == 0 else { continue }
            let full = u.path
            guard full.hasPrefix(base) else { continue }
            out.append(FileEntry(path: String(full.dropFirst(base.count)).precomposedStringWithCanonicalMapping, inode: st.st_ino,
                                 size: Int64(v?.fileSize ?? 0), modified: v?.contentModificationDate ?? .distantPast))
            if out.count > limit { throw InstinctError.refused("This folder holds more than \(limit) files. Pick a smaller one.") }
        }
        return out.sorted { $0.path < $1.path }
    }

    public func record(_ f: FileEntry, contents: Bool, at current: String? = nil) -> Record {
        let ns = f.name as NSString
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: f.modified)
        var fields = ["name": ns.deletingPathExtension, "ext": ns.pathExtension,
                      "modified": Day(year: c.year ?? 0, month: c.month ?? 0, day: c.day).flatMap { DateFormat.isoDay.render($0) } ?? ""]
        if contents { fields.merge(Self.fields(in: root.appendingPathComponent(current ?? f.path))) { a, _ in a } }
        return Record(fields)
    }

    public func records(_ files: [FileEntry], contents: Bool, at current: [UInt64: String] = [:]) -> [Record] {
        guard contents, files.count > 8 else { return files.map { record($0, contents: contents, at: current[$0.inode]) } }
        let out = UnsafeMutableBufferPointer<Record>.allocate(capacity: files.count)
        out.initialize(repeating: Record([:]))
        defer { out.deinitialize(); out.deallocate() }
        nonisolated(unsafe) let sink = out
        DispatchQueue.concurrentPerform(iterations: files.count) { i in
            autoreleasepool { sink[i] = record(files[i], contents: true, at: current[files[i].inode]) }
        }
        return Array(out)
    }

    static let plain: Set<String> = ["txt", "md", "markdown", "eml", "log", "text", "rst", "org", "yaml", "yml", "ini"]
    static let images: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff"]

    /// Facts found inside a document: labelled values, first line, first date and amount.
    static func fields(in url: URL) -> [String: String] {
        let ext = url.pathExtension.lowercased()
        var text = ""
        if plain.contains(ext) {
            guard let h = try? FileHandle(forReadingFrom: url) else { return [:] }
            defer { try? h.close() }
            text = String(decoding: (try? h.read(upToCount: 65536)) ?? Data(), as: UTF8.self)
        } else if ext == "pdf" {
            #if canImport(PDFKit)
            if let d = PDFDocument(url: url) { text = (0..<min(2, d.pageCount)).compactMap { d.page(at: $0)?.string }.joined(separator: "\n") }
            #endif
        } else if images.contains(ext) { text = ocr(url) }
        return parse(text)
    }

    static func ocr(_ url: URL) -> String {
        #if canImport(Vision)
        let request = VNRecognizeTextRequest(); request.recognitionLevel = .fast
        try? VNImageRequestHandler(url: url).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        #else
        return ""
        #endif
    }

    /// Values are made safe for use in a path here, so no document can smuggle in a folder separator.
    public static func parse(_ text: String) -> [String: String] {
        func safe(_ s: some StringProtocol) -> String {
            s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespaces) }
        var out: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline).prefix(80) {
            let l = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t*#_>"))
            guard !l.isEmpty else { continue }
            if out["text.title"] == nil, l.count <= 80 { out["text.title"] = safe(l) }
            if let c = l.firstIndex(of: ":") {
                let k = l[..<c].trimmingCharacters(in: CharacterSet(charactersIn: " *_")), v = safe(l[l.index(after: c)...])
                if (2...24).contains(k.count), Text.words(k).count <= 3, k.first!.isLetter, (1...80).contains(v.count), out.count < 24, out["text." + k] == nil {
                    out["text." + k] = v
                }
            }
        }
        return out
    }
}
