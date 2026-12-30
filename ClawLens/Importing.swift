import Foundation
import ImageIO
import PhotosUI
import PDFKit
import UniformTypeIdentifiers
import Vision
import SwiftUI

enum Importer {
    static let types: [UTType] = [.plainText, .pdf]

    static func document(_ url: URL) async throws -> Reading {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let title = url.deletingPathExtension().lastPathComponent
        let kind = url.pathExtension.lowercased()
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let limit = kind == "txt" ? Reading.byteLimit : 64_000_000
        guard let data = try file.read(upToCount: limit + 1) else { throw ReadingError.empty }
        guard data.count <= limit else { throw ReadingError.tooLarge }
        try Task.checkCancellation()
        switch kind {
        case "pdf":
            guard let pdf = PDFDocument(data: data) else { throw ReadingError.corrupt }
            guard !pdf.isEncrypted, !pdf.isLocked, pdf.allowsCopying else { throw ReadingError.protectedFile }
            guard pdf.pageCount <= 1200 else { throw ReadingError.tooLarge }
            var body = ""
            for i in 0..<pdf.pageCount {
                try Task.checkCancellation()
                let page = autoreleasepool { pdf.page(at: i)?.string ?? "" }
                body += page + "\n\n"
                guard body.utf8.count <= Reading.byteLimit else { throw ReadingError.tooLarge }
            }
            return try Reading(title: title, text: body, source: .document)
        case "epub":
            return try EPUB.read(data, fallbackTitle: title)
        case "acsm":
            throw ReadingError.lockedBook
        default:
            guard data.count <= Reading.byteLimit, var body = String(data: data, encoding: .utf8) else {
                throw ReadingError.unsupported
            }
            if body.first == "\u{FEFF}" { body.removeFirst() }
            return try Reading(title: title, text: body, source: .text)
        }
    }

    static func scan(_ bytes: Data) async throws -> String {
        try Task.checkCancellation()
        guard bytes.count <= 32_000_000,
              let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              (1...32000).contains(width), (1...32000).contains(height), width * height <= 80_000_000
        else { throw ReadingError.unreadable }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 3000,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw ReadingError.unreadable }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        try Task.checkCancellation()
        let rows = (request.results ?? []).compactMap { item -> (CGRect, String)? in
            guard let line = item.topCandidates(1).first?.string, !line.isEmpty else { return nil }
            return (item.boundingBox, line)
        }
        guard !rows.isEmpty else { throw ReadingError.unreadable }
        var body = ""
        var previous: CGRect?
        for (box, line) in rows {
            if let previous {
                let gap = previous.minY - box.maxY
                let paragraph = gap > max(previous.height, box.height) * 0.94 ||
                    box.minX - previous.minX > 0.05 || box.midY > previous.midY + box.height
                body += paragraph ? "\n\n" : " "
            }
            body += line
            previous = box
        }
        return body
    }
}

struct ScriptFile: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    let text: String
    private var filename: String?
    init(_ text: String, filename: String? = nil) { self.text = text; self.filename = filename }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, let text = String(data: data, encoding: .utf8)
        else { throw ReadingError.unsupported }
        self.text = text
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let file = FileWrapper(regularFileWithContents: Data(text.utf8))
        file.preferredFilename = filename
        return file
    }
}
