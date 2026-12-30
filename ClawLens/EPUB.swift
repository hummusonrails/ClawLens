import Foundation
import zlib

/// A bounded, in-memory reader for the linear XHTML spine of unprotected EPUBs.
/// Nothing is extracted to disk, loaded into a browser or resolved over a network.
enum EPUB {
    static func read(_ data: Data, fallbackTitle: String = "Untitled book") throws -> Reading {
        var zip = try Directory(data)
        let container = try Chapter.parse(zip.read("META-INF/container.xml"), mode: .container)
        guard let path = container.package else { throw ReadingError.corrupt }
        let root = try relative(path, to: "")
        let book = try Chapter.parse(zip.read(root), mode: .package)
        var text = ""
        var marks: [(offset: Int, title: String)] = []
        for id in book.spine {
            try Task.checkCancellation()
            guard let href = book.manifest[id] else { throw ReadingError.unsupported }
            let name = try relative(href, to: root)
            let section = try Chapter.parse(zip.read(name), mode: .text)
            let page = section.body.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !page.isEmpty else { continue }
            if !text.isEmpty { text += "\n\n" }
            let start = text.utf8.count
            guard start + page.utf8.count <= Reading.byteLimit else { throw ReadingError.tooLarge }
            if section.headings.isEmpty, marks.count < 3000 {
                // Some publishers use styled paragraphs instead of heading tags.
                let first = page.prefix { !$0.isNewline }
                let label = first.utf8.count <= 120 ? String(first) : section.title
                marks.append((start, label.isEmpty ? "Section \(marks.count + 1)" : label))
            } else {
                let padding = section.body.prefix(while: \.isWhitespace).utf8.count
                for heading in section.headings where marks.count < 3000 {
                    marks.append((start + max(0, heading.offset - padding), heading.title))
                }
            }
            text += page
        }
        var reading = try Reading(title: book.title.isEmpty ? fallbackTitle : book.title,
                                  text: text, source: .book, author: book.author.isEmpty ? nil : book.author)
        try Task.checkCancellation()
        reading.indexChapters(marks)
        return reading
    }

    private static func relative(_ href: String, to base: String) throws -> String {
        let ref = href.prefix { $0 != "#" }
        guard let path = String(ref).removingPercentEncoding, !path.isEmpty, !path.hasPrefix("/"),
              !path.contains("\\"), !path.contains(":"), !path.utf8.contains(0) else { throw ReadingError.corrupt }
        var parts = Array(base.split(separator: "/").dropLast())
        for part in path.split(separator: "/") {
            if part == ".." {
                guard parts.popLast() != nil else { throw ReadingError.corrupt }
            } else if part != "." { parts.append(part) }
        }
        return parts.joined(separator: "/")
    }

    private struct Directory {
        struct Entry {
            let offset: Int, method: Int, size: Int, plain: Int, crc: Int, flags: Int
        }
        let bytes: Data
        let boundary: Int
        var items: [String: Entry] = [:]
        var allowance = 16_000_000
        private var excluded: Set<String> = []

        init(_ bytes: Data) throws {
            guard bytes.count >= 22, bytes.startIndex == 0 else { throw ReadingError.corrupt }
            guard bytes.count <= 64_000_000 else { throw ReadingError.tooLarge }
            self.bytes = bytes
            var tail = bytes.count - 22
            let lower = max(0, tail - 65_535)
            while tail > lower, bytes.u32(tail) != 0x06054b50 { tail -= 1 }
            guard bytes.u32(tail) == 0x06054b50, bytes.u32(tail + 4) == 0,
                  tail + 22 + bytes.u16(tail + 20) == bytes.count,
                  bytes.u16(tail + 8) == bytes.u16(tail + 10) else { throw ReadingError.corrupt }
            let count = bytes.u16(tail + 10)
            guard count <= 6000 else { throw ReadingError.tooLarge }
            boundary = bytes.u32(tail + 16)
            guard boundary + bytes.u32(tail + 12) == tail else { throw ReadingError.corrupt }
            var p = boundary
            for _ in 0..<count {
                guard p + 46 <= tail, bytes.u32(p) == 0x02014b50 else { throw ReadingError.corrupt }
                let end = p + 46 + bytes.u16(p + 28)
                guard end <= tail, end <= p + 4142,
                      let name = String(data: bytes[(p+46)..<end], encoding: .utf8), items[name] == nil
                else { throw ReadingError.corrupt }
                items[name] = Entry(offset: bytes.u32(p+42), method: bytes.u16(p+10), size: bytes.u32(p+20),
                                    plain: bytes.u32(p+24), crc: bytes.u32(p+16), flags: bytes.u16(p+8))
                p = end + bytes.u16(p+30) + bytes.u16(p+32)
            }
            guard p == tail else { throw ReadingError.corrupt }
            // Some DRM-free editions protect embedded fonts. We use system type
            // and never read those entries, even if the spine points to one.
            let notices = items.keys.filter { $0.lowercased() == "meta-inf/encryption.xml" }
            if let notice = notices.first {
                guard notices.count == 1, let info = try? Chapter.parse(read(notice), mode: .assets),
                      !info.fonts.isEmpty, !info.inAsset else { throw ReadingError.lockedBook }
                excluded = info.fonts
            }
        }

        mutating func read(_ name: String) throws -> Data {
            guard !excluded.contains(name) else { throw ReadingError.lockedBook }
            guard let item = items[name] else { throw ReadingError.corrupt }
            let p = item.offset
            guard p + 30 <= boundary, bytes.u32(p) == 0x04034b50,
                  bytes.u16(p+8) == item.method else { throw ReadingError.corrupt }
            guard (bytes.u16(p+6) | item.flags) & 1 == 0 else { throw ReadingError.lockedBook }
            let length = bytes.u16(p+26), start = p + 30 + length + bytes.u16(p+28)
            guard start + item.size <= boundary, item.plain > 0,
                  String(data: bytes[(p+30)..<(p+30+length)], encoding: .utf8) == name else { throw ReadingError.corrupt }
            allowance -= item.plain + item.size
            guard allowance >= 0, item.plain <= 4_000_000 else { throw ReadingError.tooLarge }
            let packed = bytes[start..<(start + item.size)]
            let result: Data
            if item.method == 0, item.size == item.plain {
                result = Data(packed)
            } else if item.method == 8 {
                var stream = z_stream()
                guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
                else { throw ReadingError.corrupt }
                defer { inflateEnd(&stream) }
                var output = Data(count: item.plain)
                let status = packed.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
                    output.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) in
                        stream.next_in = UnsafeMutablePointer(mutating: src.bindMemory(to: Bytef.self).baseAddress)
                        stream.avail_in = uInt(src.count)
                        stream.next_out = dst.bindMemory(to: Bytef.self).baseAddress
                        stream.avail_out = uInt(dst.count)
                        return inflate(&stream, Z_FINISH)
                    }
                }
                guard status == Z_STREAM_END, stream.total_out == item.plain, stream.total_in == item.size
                else { throw ReadingError.corrupt }
                result = output
            } else { throw ReadingError.unsupported }
            let check = result.withUnsafeBytes { crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt($0.count)) }
            guard check == item.crc else { throw ReadingError.corrupt }
            return result
        }
    }

    private final class Chapter: NSObject, XMLParserDelegate {
        enum Mode { case container, package, text, assets }
        let mode: Mode
        var fonts = Set<String>()
        var inAsset = false
        private var target: String?
        var manifest: [String: String] = [:]
        var package: String?
        var spine: [String] = []
        var body = ""
        var title = ""
        var author = ""
        var headings: [(offset: Int, title: String)] = []
        private var field: (name: String, depth: Int, offset: Int)?
        private var label = ""
        var inside = false
        var skip = 0
        var depth = 0
        init(mode: Mode) { self.mode = mode }
        static func parse(_ bytes: Data, mode: Mode) throws -> Chapter {
            guard var raw = String(data: bytes, encoding: .utf8), !raw.utf8.contains(0),
                  !raw.localizedCaseInsensitiveContains("<!ENTITY") else { throw ReadingError.corrupt }
            if let start = raw.range(of: "<!DOCTYPE", options: .caseInsensitive),
               let end = raw[start.upperBound...].firstIndex(of: ">") {
                raw.removeSubrange(start.lowerBound...end)
            }
            guard !raw.localizedCaseInsensitiveContains("<!DOCTYPE") else { throw ReadingError.corrupt }
            raw = raw.replacingOccurrences(of: "&nbsp;", with: " ")
            let parser = XMLParser(data: Data(raw.utf8))
            parser.shouldResolveExternalEntities = false
            parser.externalEntityResolvingPolicy = .never
            parser.shouldProcessNamespaces = true
            let chapter = Chapter(mode: mode)
            parser.delegate = chapter
            guard parser.parse(), parser.parserError == nil else { throw ReadingError.corrupt }
            return chapter
        }
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes a: [String: String]) {
            depth += 1
            if depth > 80 { return parser.abortParsing() }
            if mode == .assets {
                switch name {
                case "EncryptedData":
                    guard !inAsset else { return parser.abortParsing() }
                    inAsset = true
                case "CipherReference":
                    guard inAsset, target == nil, let uri = a["URI"], !uri.contains("#"),
                          let path = try? EPUB.relative(uri, to: ""),
                          [".ttf", ".otf", ".woff", ".woff2"].contains(where: path.lowercased().hasSuffix)
                    else { return parser.abortParsing() }
                    target = path
                case "CipherValue": parser.abortParsing()
                default: break
                }
                return
            }
            if mode == .container, name == "rootfile", package == nil { package = a["full-path"] }
            if mode == .package {
                if name == "item", a["media-type"] == "application/xhtml+xml", let id = a["id"] { manifest[id] = a["href"] }
                if name == "itemref", a["linear"] != "no", let id = a["idref"] { spine.append(id) }
                if spine.count > 3000 { parser.abortParsing() }
            }
            if mode == .text {
                if skip > 0 || ["script","style","object","iframe","noscript","template","audio","video","svg"].contains(name.lowercased())
                    || a["hidden"] != nil || a["aria-hidden"] == "true" { skip += 1; return }
                if name == "body" { inside = true }
            }
            let heading = inside && ["h1","h2","h3","h4","h5","h6"].contains(name)
            if heading && !body.isEmpty && body.last != "\n" { body += "\n" }
            if field == nil, heading || (name == "title" && !inside && title.isEmpty)
                || (mode == .package && name == "creator" && author.isEmpty) {
                field = (name, depth, body.utf8.count)
                label = ""
            }
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if mode == .assets, name == "EncryptedData" {
                guard let target else { return parser.abortParsing() }
                fonts.insert(target)
                self.target = nil
                inAsset = false
            }
            if let field, field.depth == depth {
                let clean = label.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                if !clean.isEmpty, clean.utf8.count <= 1024 {
                    switch field.name {
                    case "title": title = clean
                    case "creator": author = String(clean.prefix(100))
                    default:
                        if headings.count < 3000 {
                            headings.append((field.offset + label.prefix(while: \.isWhitespace).utf8.count, String(clean.prefix(128))))
                        }
                    }
                }
                self.field = nil
            }
            depth -= 1
            if skip > 0 { skip -= 1; return }
            if name == "body" { inside = false }
            if inside && ["p","div","blockquote","li","h1","h2","h3","h4","h5","h6","br","tr","section"].contains(name) {
                body += "\n"
            }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard skip == 0 else { return }
            let visible = string.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
            if inside { body += visible }
            if field != nil, label.utf8.count <= 1024 { label += visible }
        }
        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            self.parser(parser, foundCharacters: String(decoding: CDATABlock, as: UTF8.self))
        }
    }
}

private extension Data {
    // Called only after bounding each complete directory or entry header.
    func u16(_ offset: Int) -> Int { Int(self[offset]) | (Int(self[offset+1]) << 8) }
    func u32(_ offset: Int) -> Int { u16(offset) | (u16(offset+2) << 16) }
}
