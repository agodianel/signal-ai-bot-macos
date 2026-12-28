import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// A file someone sent the bot, or one Claude made. Each has its own folder, so names never clash.
nonisolated struct SharedFile: Codable, Hashable, Sendable {
    let url: URL
    let type: String            // like image/jpeg

    var name: String { url.lastPathComponent }
    var size: Int { (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
    var isRecording: Bool { type.hasPrefix("audio/") || type.hasPrefix("video/") }
}

/// Keeps shared files only as long as they're needed. signal-cli downloads the files of every chat;
/// this takes the ones meant for the bot and deletes the others as soon as they arrive.
nonisolated enum FileStore {
    static let largest = 90_000_000
    static let hours = 24.0
    static let mostTogether = 2_000_000_000
    static var folder: URL { AppFiles.folder.appending(path: "Files") }

    /// Keeps only the last part of a name, so it can't point anywhere else.
    static func safeName(_ name: String?, type: String) -> String {
        let last = (name ?? "").split(whereSeparator: { "/\\:".contains($0) }).last.map(String.init) ?? ""
        let clean = String(String.UnicodeScalarView(last.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if clean.isEmpty { return "file." + (UTType(mimeType: type)?.preferredFilenameExtension ?? "bin") }
        let kind = (clean as NSString).pathExtension
        return kind.isEmpty ? String(clean.prefix(100)) : String((clean as NSString).deletingPathExtension.prefix(100)) + "." + kind.prefix(10)
    }

    static func place(_ name: String) throws -> URL {
        let own = folder.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return own.appending(path: name)
    }

    static func save(_ data: Data, name: String?, type: String) throws -> SharedFile {
        let url = try place(safeName(name, type: type))
        try data.write(to: url)
        return SharedFile(url: url, type: type)
    }

    /// For a file that isn't needed after sending.
    static func discard(_ file: SharedFile) {
        let own = file.url.deletingLastPathComponent()
        if own.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path { try? FileManager.default.removeItem(at: own) }
    }

    /// Empties signal-cli's copies for one event. Files are returned only when `keep` is true.
    static func collect(from event: JSONValue, attachments: [JSONValue], keep: Bool, dataDirectory: String) -> [SharedFile] {
        let custom = dataDirectory.trimmingCharacters(in: .whitespaces)
        let base = custom.isEmpty
            ? URL(fileURLWithPath: ProcessInfo.processInfo.environment["XDG_DATA_HOME"] ?? NSHomeDirectory() + "/.local/share").appending(path: "signal-cli")
            : URL(fileURLWithPath: (custom as NSString).expandingTildeInPath)
        func location(_ id: String) -> URL? {
            guard !id.isEmpty, !id.contains("/"), !id.hasPrefix(".") else { return nil }
            return base.appending(path: "attachments").appending(path: id)
        }
        var kept: [SharedFile] = []
        if keep, size() < mostTogether {
            for item in attachments.prefix(10) {
                guard let id = item["id"]?.string, let source = location(id) else { continue }
                let type = item["contentType"]?.string ?? "application/octet-stream"
                let file = SharedFile(url: source, type: type)
                guard file.size > 0, file.size <= largest, let target = try? place(safeName(item["filename"]?.string, type: type)),
                      (try? FileManager.default.moveItem(at: source, to: target)) != nil else { continue }
                kept.append(SharedFile(url: target, type: type))
            }
        }
        // Whatever is left, including previews and quoted pictures.
        for id in ids(in: event) { if let url = location(id) { try? FileManager.default.removeItem(at: url) } }
        return kept
    }

    private static func size() -> Int {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        var total = 0
        while let file = files?.nextObject() as? URL { total += (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        return total
    }

    private static func ids(in value: JSONValue) -> [String] {
        switch value {
        case .object(let fields):
            let own = value["contentType"] != nil ? [value["id"]?.string].compactMap { $0 } : []
            return own + fields.values.flatMap(ids)
        case .array(let items): return items.flatMap(ids)
        default: return []
        }
    }

    /// Clears files older than a day, or all of them when the app starts.
    static func clean(all: Bool = false) {
        for item in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            let made = (try? item.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            if all || Date().timeIntervalSince(made) > hours * 3600 { try? FileManager.default.removeItem(at: item) }
        }
    }
}

extension SharedFile {
    nonisolated static let longestInline = 50      // PDF pages; longer ones are read piece by piece in the sandbox

    /// A copy Claude can look at: upright, a sensible size, and JPEG whatever the original was.
    nonisolated func picture(longestSide: Int) -> Data? {
        guard type.hasPrefix("image/"), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: longestSide] as CFDictionary) else { return nil }
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }

    /// The part of a message that shows this file to Claude. Nil for kinds it can only open in the sandbox.
    nonisolated var preview: JSONValue? {
        func block(_ kind: String, _ media: String, _ data: Data) -> JSONValue {
            .object(["type": .string(kind), "source": .object([
                "type": .string("base64"), "media_type": .string(media), "data": .string(data.base64EncodedString())])])
        }
        if let picture = picture(longestSide: 2000) { return block("image", "image/jpeg", picture) }
        if type == "application/pdf" || url.pathExtension.lowercased() == "pdf", size <= 30_000_000,
           let pdf = PDFDocument(url: url), !pdf.isLocked, (1...Self.longestInline).contains(pdf.pageCount), let data = try? Data(contentsOf: url) {
            return block("document", "application/pdf", data)
        }
        return nil
    }
}
