import Darwin
import Foundation
import ImageIO

/// New saves and imports use the same commit boundary. Only immutable bytes cross actors.
nonisolated enum VerifiedArchive {
    case scene, item

    func save(_ files: [(name: String, data: Data)], to destination: URL) throws {
        let required = self == .scene
            ? ["metadata.txt", "thumb.png", "thumb_big.png"]
            : ["meta.txt", "poster.png", "assets.xml"]
        for name in required where !files.contains(where: { $0.name == name && !$0.data.isEmpty }) {
            throw ZipError(message: "Missing or empty \(name)")
        }
        try install(ZipStore.archive(files), to: destination)
    }

    func install(_ bytes: Data, to destination: URL) throws {
        let directory = destination.deletingLastPathComponent()
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let pending = directory.appendingPathComponent(".saving-\(UUID().uuidString).tmp")
        do {
            try bytes.write(to: pending, options: .withoutOverwriting)
            try synchronize(pending)
            let stored = try Data(contentsOf: pending, options: .mappedIfSafe)
            guard stored == bytes else {
                throw ZipError(message: "Saved bytes differ from \(destination.lastPathComponent)")
            }
            try verify(stored, requiresThumbnail: true)
            // Same directory: rename replaces an existing destination in one operation.
            guard Darwin.rename(pending.path, destination.path) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
        } catch {
            try? fm.removeItem(at: pending)
            throw error
        }
    }

    private func synchronize(_ file: URL) throws {
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.synchronize()
    }

    private func verify(_ bytes: Data, requiresThumbnail: Bool) throws {
        let index = try ZipStore.indexThrowing(in: bytes)
        guard index.contains("model.xml") else { throw ZipError(message: "Missing model.xml") }
        let thumbnail = self == .scene && index.contains("thumb_big.png") ? "thumb_big.png" : "thumb.png"
        if requiresThumbnail && !index.contains(thumbnail) {
            throw ZipError(message: "Missing \(thumbnail)")
        }
        try index.verifyEntries { name, data in
            switch name {
            case "model.xml":
                let model = try ArchiveXML.check(data, root: self == .scene ? "scene" : "unit",
                                                 child: self == .scene ? "frame" : "point")
                if self == .item && model["type"] != "bubble" && !index.contains("assets.xml") {
                    throw ZipError(message: "Missing assets.xml")
                }
            case "assets.xml" where self == .item:
                _ = try ArchiveXML.check(data, root: "unit", child: nil, assets: index)
            case thumbnail where requiresThumbnail:
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      CGImageSourceCreateImageAtIndex(source, 0, nil) != nil else {
                    throw ZipError(message: "Unreadable \(thumbnail)")
                }
            default:
                if self == .scene && name.hasSuffix(".ati") {
                    try Self.item.verify(data, requiresThumbnail: false)
                } else if self == .scene && name.hasPrefix("_bgs/") && name.hasSuffix(".zip") {
                    try ZipStore.indexThrowing(in: data).verifyEntries { _, _ in }
                }
            }
        }
    }
}

/// Streaming structural check; loading a scene here would install fonts and audio.
nonisolated private final class ArchiveXML: NSObject, XMLParserDelegate {
    private var root: String?
    private var rootAttributes: [String: String] = [:]
    private var requiredChild: String?
    private var assets: ZipStore.Index?
    private var hasAssetRows = false
    private var hasBitmap = false

    static func check(_ data: Data, root: String, child: String?, assets: ZipStore.Index? = nil) throws -> [String: String] {
        let parser = XMLParser(data: data)
        let sink = ArchiveXML()
        sink.requiredChild = child
        sink.assets = assets
        parser.delegate = sink
        let parsed = parser.parse()
        // Match UnitAssets.decodeRows: legacy Android items may omit individual rasters.
        if sink.hasAssetRows && !sink.hasBitmap {
            throw ZipError(message: "No referenced item bitmaps found")
        }
        guard parsed, parser.parserError == nil, sink.root == root, sink.requiredChild == nil else {
            throw ZipError(message: "Invalid \(assets == nil ? "model.xml" : "assets.xml") at line \(parser.lineNumber)")
        }
        let attributes = sink.rootAttributes
        if root == "scene" {
            guard let w = attributes["w"].flatMap(Double.init), w.isFinite, w > 0,
                  let h = attributes["h"].flatMap(Double.init), h.isFinite, h > 0,
                  let step = attributes["interframes"].flatMap(Int.init), step >= 0 else {
                throw ZipError(message: "Invalid scene size or interframes in model.xml")
            }
        } else if attributes["name"]?.isEmpty != false {
            throw ZipError(message: "Missing unit name")
        }
        return attributes
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        if root == nil {
            root = name
            rootAttributes = attributes
        }
        if name == requiredChild { requiredChild = nil }
        if name == "edgeAsset", let assets {
            hasAssetRows = true
            guard let bitmap = attributes["bm"], !bitmap.isEmpty else {
                parser.abortParsing()
                return
            }
            if assets.contains(bitmap) { hasBitmap = true }
        }
    }
}
