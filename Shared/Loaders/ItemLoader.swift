import Compression
import CoreGraphics
import Foundation

struct ItemLoadError: LocalizedError, CustomStringConvertible {
    let message: String
    var description: String { message }
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }

    static func text(_ error: Error) -> String {
        if let item = error as? ItemLoadError { return item.message }
        if let missing = error as? MissingManifestItem { return missing.message }
        if let scene = error as? SceneLoadError { return scene.message }
        if let incomingItem = error as? IncomingItem.Failure { return incomingItem.description }
        if let incomingScene = error as? IncomingScene.Failure { return incomingScene.description }
        if let pack = error as? IncomingPack.Failure { return pack.description }
        if let zip = error as? ZipError { return zip.message }
        let text = String(describing: error)
        if text.isEmpty { return "Item load failed" }
        return text
    }
}

enum ItemLoader {
    static func archive(resource: String, subdirectory: String) throws -> Data {
        try archive(resource: resource, subdirectory: subdirectory, ext: "ati")
    }

    static func archive(resource: String, subdirectory: String, ext: String) throws -> Data {
        guard let url = Bundle.main.url(forResource: resource, withExtension: ext, subdirectory: subdirectory)
            ?? Bundle.main.url(forResource: resource, withExtension: ext)
        else {
            throw ItemLoadError("ItemLoader missing \(subdirectory)/\(resource).\(ext) (and bundle-root \(resource).\(ext))")
        }
        do {
            return try Data(contentsOf: url)
        } catch {
            throw ItemLoadError("ItemLoader could not read \(url.path): \(error)")
        }
    }

    static func unit(from zip: Data) throws -> StickmanUnit {
        let data = try ZipStore.dataThrowing(named: "model.xml", in: zip)
        var unit = try ModelXML.parse(data)
        do {
            try unit.link()
        } catch {
            throw ItemLoadError(ItemLoadError.text(error))
        }
        return unit
    }

    static func unit(resource: String, subdirectory: String) throws -> StickmanUnit {
        try unit(from: archive(resource: resource, subdirectory: subdirectory))
    }

    static func load(resource: String, subdirectory: String) throws -> (StickmanUnit, UnitAssets, CGFloat) {
        let zip = try archive(resource: resource, subdirectory: subdirectory)
        let assets = UnitAssets()
        let unit = try load(zip: zip, into: assets)
        let scale = try ItemMeta.scale(from: try ZipStore.dataThrowing(named: "meta.txt", in: zip))
        return (unit, assets, scale)
    }

    static func load(zip: Data, into assets: UnitAssets) throws -> StickmanUnit {
        let unit = try unit(from: zip)
        try assets.loadItemFromArchive(zip, entryName: UnitAssets.atiEntryName(for: unit.name), forceReload: false)
        if unit.unitType == .bubble {
            if unit.bubble == nil {
                throw ItemLoadError("ItemLoader '\(unit.name)' bubble missing meta")
            }
            return unit
        }
        let own = UnitAssets.removeNumber(unit.name)
        if !assets.hasAssetsFor(unitName: own) {
            throw ItemLoadError("ItemLoader assets missing unit '\(unit.name)'")
        }
        return unit
    }

    static func thumb(from zip: Data, name: String) throws -> CGImage {
        let data = try ZipStore.dataThrowing(named: "thumb.png", in: zip)
        return try PNGImage.loaded(from: data, name: "\(name)/thumb.png")
    }
}

enum PNGImage {
    static func cgImage(from data: Data, name: String) -> CGImage {
        do {
            return try loaded(from: data, name: name)
        } catch {
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError(ItemLoadError.text(error))
        }
    }

    nonisolated static func loaded(from data: Data, name: String) throws -> CGImage {
        guard let provider = CGDataProvider(data: data as CFData) else {
            throw ItemLoadError("PNGImage '\(name)' has no data provider")
        }
        guard let image = CGImage(
            pngDataProviderSource: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        ) else {
            throw ItemLoadError("PNGImage '\(name)' is not a PNG")
        }
        return decoded(image)
    }

    /// Forces PNG decompression once so `CGDataProvider` does not retain compressed archive slices
    /// or re-decode lazily on the main thread during scroll rendering.
    nonisolated private static func decoded(_ image: CGImage) -> CGImage {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return image }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return image
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }
}

enum ItemMeta {
    static func scale(from data: Data) throws -> CGFloat {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ItemLoadError("ItemLoader meta.txt is not JSON")
        }
        guard let number = object["scale"] as? NSNumber else {
            throw ItemLoadError("ItemLoader meta.txt missing scale")
        }
        let scale = CGFloat(truncating: number)
        if scale <= 0 {
            throw ItemLoadError("ItemLoader meta.txt scale is \(scale)")
        }
        return scale
    }
}

nonisolated struct ZipError: LocalizedError, CustomStringConvertible {
    let message: String
    var description: String { message }
    var errorDescription: String? { message }
}

nonisolated enum ZipStore {
    static let store: UInt16 = 0
    static let deflate: UInt16 = 8
    /// Declared uncompressed size of one entry.
    static let maxEntryUncompressed = 1024 * 1024 * 1024
    /// Sum of declared uncompressed sizes.
    static let maxTotalUncompressed = 1024 * 1024 * 1024
    static let maxEntries = 4000

    /// False when the bytes have no zip end-of-central-directory record.
    static func isArchive(_ data: Data) -> Bool {
        (try? eocdOffset(in: data)) != nil
    }

    struct Index {
        fileprivate let zip: Data
        fileprivate let entriesByName: [String: Entry]
        fileprivate let entriesByLastComponent: [String: Entry]
        let names: [String]

        func contains(_ name: String) -> Bool {
            entriesByName[name] != nil
        }

        func verifyEntries(_ inspect: (String, Data) throws -> Void) throws {
            for (name, entry) in entriesByName {
                let data = try dataThrowing(named: name)
                guard CRC32.hash(data) == entry.crc else {
                    throw ZipError(message: "ZIP checksum mismatch for '\(name)'")
                }
                try inspect(name, data)
            }
        }

        func dataThrowing(named name: String) throws -> Data {
            guard let entry = entriesByName[name] else {
                throw ZipError(message: "ItemLoader zip missing '\(name)'")
            }
            return try ZipStore.payload(
                zip: zip,
                localOffset: entry.localOffset,
                method: entry.method,
                compressed: entry.compressed,
                uncompressed: entry.uncompressed
            )
        }

        func dataAtiThrowing(file: String) throws -> Data {
            guard let entry = entriesByName["items/\(file)"] ?? entriesByLastComponent[file] else {
                throw ZipError(message: "ItemLoader zip missing '\(file)'")
            }
            return try ZipStore.payload(
                zip: zip,
                localOffset: entry.localOffset,
                method: entry.method,
                compressed: entry.compressed,
                uncompressed: entry.uncompressed
            )
        }
    }

    static func indexThrowing(in zip: Data) throws -> Index {
        let all = try entries(in: zip)
        var byName: [String: Entry] = [:]
        byName.reserveCapacity(all.count)
        var byLastComponent: [String: Entry] = [:]
        byLastComponent.reserveCapacity(all.count)
        var names: [String] = []
        names.reserveCapacity(all.count)
        for entry in all {
            byName[entry.name] = entry
            let last = (entry.name as NSString).lastPathComponent
            if byLastComponent[last] == nil || entry.name == "items/\(last)" {
                byLastComponent[last] = entry
            }
            names.append(entry.name)
        }
        return Index(zip: zip, entriesByName: byName, entriesByLastComponent: byLastComponent, names: names)
    }

    static func namesThrowing(in zip: Data) throws -> [String] {
        try entries(in: zip).map(\.name)
    }

    static func dataThrowing(named name: String, in zip: Data) throws -> Data {
        for entry in try entries(in: zip) where entry.name == name {
            return try payload(
                zip: zip,
                localOffset: entry.localOffset,
                method: entry.method,
                compressed: entry.compressed,
                uncompressed: entry.uncompressed
            )
        }
        throw ZipError(message: "ItemLoader zip missing '\(name)'")
    }

    static func dataAtiThrowing(file: String, in zip: Data) throws -> Data {
        let matches = try entries(in: zip).filter { ($0.name as NSString).lastPathComponent == file }
        if matches.isEmpty {
            throw ZipError(message: "ItemLoader zip missing '\(file)'")
        }
        let entry = matches.first(where: { $0.name == "items/\(file)" }) ?? matches[0]
        return try payload(
            zip: zip,
            localOffset: entry.localOffset,
            method: entry.method,
            compressed: entry.compressed,
            uncompressed: entry.uncompressed
        )
    }

    static func archive(_ files: [(name: String, data: Data)]) throws -> Data {
        if files.isEmpty {
            throw ZipError(message: "ZipStore archive has no files")
        }
        var seen = Set<String>()
        var locals = Data()
        var central = Data()
        var count: UInt16 = 0
        for file in files {
            let name = file.name
            let payload = file.data
            if name.isEmpty || name.hasPrefix("/") || name.hasSuffix("/") {
                throw ZipError(message: "ZipStore refuses entry '\(name)'")
            }
            if name.split(separator: "/", omittingEmptySubsequences: false).contains("..") {
                throw ZipError(message: "ZipStore refuses entry '\(name)'")
            }
            if seen.contains(name) {
                throw ZipError(message: "ZipStore duplicate entry '\(name)'")
            }
            seen.insert(name)
            guard let nameData = name.data(using: .utf8) else {
                throw ZipError(message: "ZipStore entry '\(name)' is not UTF-8")
            }
            if nameData.count > 0xFFFF {
                throw ZipError(message: "ZipStore entry '\(name)' name is \(nameData.count) bytes")
            }
            if payload.count > Int(UInt32.max) {
                throw ZipError(message: "ZipStore entry '\(name)' is \(payload.count) bytes")
            }
            let crc = CRC32.hash(payload)
            let size = UInt32(payload.count)
            let localOffset = UInt32(locals.count)
            locals.appendU32(0x0403_4b50)
            locals.appendU16(20)
            locals.appendU16(0)
            locals.appendU16(store)
            locals.appendU16(0)
            locals.appendU16(0)
            locals.appendU32(crc)
            locals.appendU32(size)
            locals.appendU32(size)
            locals.appendU16(UInt16(nameData.count))
            locals.appendU16(0)
            locals.append(nameData)
            locals.append(payload)

            central.appendU32(0x0201_4b50)
            central.appendU16(20)
            central.appendU16(20)
            central.appendU16(0)
            central.appendU16(store)
            central.appendU16(0)
            central.appendU16(0)
            central.appendU32(crc)
            central.appendU32(size)
            central.appendU32(size)
            central.appendU16(UInt16(nameData.count))
            central.appendU16(0)
            central.appendU16(0)
            central.appendU16(0)
            central.appendU16(0)
            central.appendU32(0)
            central.appendU32(localOffset)
            central.append(nameData)
            if count == UInt16.max {
                throw ZipError(message: "ZipStore archive exceeds \(UInt16.max) entries")
            }
            count += 1
        }
        let cdOffset = UInt32(locals.count)
        let cdSize = UInt32(central.count)
        var out = locals
        out.append(central)
        out.appendU32(0x0605_4b50)
        out.appendU16(0)
        out.appendU16(0)
        out.appendU16(count)
        out.appendU16(count)
        out.appendU32(cdSize)
        out.appendU32(cdOffset)
        out.appendU16(0)
        return out
    }

    nonisolated fileprivate struct Entry {
        var name: String
        var crc: UInt32
        var method: UInt16
        var compressed: Int
        var uncompressed: Int
        var localOffset: Int
    }

    private static func entries(in zip: Data) throws -> [Entry] {
        guard let eocd = try eocdOffset(in: zip) else {
            throw ZipError(message: "ItemLoader zip has no EOCD")
        }
        let cdOffset = Int(try zip.u32(eocd + 16))
        let cdEntries = Int(try zip.u16(eocd + 10))
        if cdOffset < 0 || cdOffset >= zip.count || cdEntries <= 0 {
            throw ZipError(message: "ItemLoader zip central directory invalid")
        }
        if cdEntries > maxEntries {
            throw ZipError(message: "ZipStore archive has \(cdEntries) entries")
        }
        var cursor = cdOffset
        var result: [Entry] = []
        var seen = Set<String>()
        var totalUncompressed = 0
        for _ in 0..<cdEntries {
            if try zip.u32(cursor) != 0x02014b50 {
                throw ZipError(message: "ItemLoader zip central directory signature missing")
            }
            let flags = try zip.u16(cursor + 8)
            if flags & 1 != 0 {
                throw ZipError(message: "ZipStore archive is password-protected")
            }
            let method = try zip.u16(cursor + 10)
            let crc = try zip.u32(cursor + 16)
            let compressed = Int(try zip.u32(cursor + 20))
            let uncompressed = Int(try zip.u32(cursor + 24))
            let nameLen = Int(try zip.u16(cursor + 28))
            let extraLen = Int(try zip.u16(cursor + 30))
            let commentLen = Int(try zip.u16(cursor + 32))
            let localOff = Int(try zip.u32(cursor + 42))
            let entryName = try zip.string(cursor + 46, nameLen)
            cursor += 46 + nameLen + extraLen + commentLen
            if method != store && method != deflate {
                throw ZipError(message: "ZipStore entry '\(entryName)' method \(method) is not STORE or DEFLATE")
            }
            if entryName.isEmpty || entryName.hasPrefix("/") || entryName.contains("\\")
                || entryName.split(separator: "/", omittingEmptySubsequences: false).contains("..")
            {
                throw ZipError(message: "ZipStore refuses entry '\(entryName)'")
            }
            if seen.contains(entryName) {
                throw ZipError(message: "ZipStore duplicate entry '\(entryName)'")
            }
            seen.insert(entryName)
            if uncompressed > maxEntryUncompressed {
                throw ZipError(message: "ZipStore entry '\(entryName)' uncompressed size \(uncompressed)")
            }
            totalUncompressed += uncompressed
            if totalUncompressed > maxTotalUncompressed {
                throw ZipError(message: "ZipStore archive uncompressed size \(totalUncompressed)")
            }
            result.append(
                Entry(
                    name: entryName,
                    crc: crc,
                    method: method,
                    compressed: compressed,
                    uncompressed: uncompressed,
                    localOffset: localOff
                )
            )
        }
        return result
    }

    private static func payload(
        zip: Data,
        localOffset: Int,
        method: UInt16,
        compressed: Int,
        uncompressed: Int
    ) throws -> Data {
        if try zip.u32(localOffset) != 0x04034b50 {
            throw ZipError(message: "ItemLoader zip local header signature missing")
        }
        let nameLen = Int(try zip.u16(localOffset + 26))
        let extraLen = Int(try zip.u16(localOffset + 28))
        let dataStart = localOffset + 30 + nameLen + extraLen
        let dataEnd = dataStart + compressed
        if compressed < 0 || dataStart < 0 || dataEnd > zip.count {
            throw ZipError(message: "ItemLoader zip entry data out of range")
        }
        switch method {
        case store:
            if compressed != uncompressed {
                throw ZipError(message: "ItemLoader stored entry size \(compressed) != \(uncompressed)")
            }
            return zip.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return Data() }
                return Data(bytes: base.advanced(by: dataStart), count: compressed)
            }
        case deflate:
            return try inflate(zip, offset: dataStart, compressedSize: compressed, uncompressedSize: uncompressed)
        default:
            throw ZipError(message: "ItemLoader zip method \(method) is not STORE or DEFLATE")
        }
    }

    private static func eocdOffset(in zip: Data) throws -> Int? {
        if zip.count < 22 { return nil }
        let minStart = max(0, zip.count - 22 - 0xFFFF)
        var i = zip.count - 22
        while i >= minStart {
            if try zip.u32(i) == 0x06054b50 { return i }
            i -= 1
        }
        return nil
    }

    private static func inflate(
        _ zip: Data,
        offset: Int,
        compressedSize: Int,
        uncompressedSize: Int
    ) throws -> Data {
        // Android writes empty, deflated .name markers. The decoder needs a nonempty buffer.
        if uncompressedSize == 0 {
            guard compressedSize == 2, try zip.u16(offset) == 0x0003 else {
                throw ZipError(message: "Invalid empty DEFLATE entry")
            }
            return Data()
        }
        if uncompressedSize > maxEntryUncompressed {
            throw ZipError(message: "ZipStore deflate uncompressed size \(uncompressedSize)")
        }
        var dest = Data(count: uncompressedSize)
        let written = zip.withUnsafeBytes { src -> Int in
            guard let srcRaw = src.baseAddress else { return 0 }
            let srcBase = srcRaw.advanced(by: offset).assumingMemoryBound(to: UInt8.self)
            return dest.withUnsafeMutableBytes { dst in
                guard let dstBase = dst.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(
                    dstBase,
                    uncompressedSize,
                    srcBase,
                    compressedSize,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        if written != uncompressedSize {
            throw ZipError(message: "ItemLoader deflate wrote \(written) expected \(uncompressedSize)")
        }
        return dest
    }
}

nonisolated private enum CRC32 {
    static let table: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                if c & 1 != 0 {
                    c = 0xEDB8_8320 ^ (c >> 1)
                } else {
                    c >>= 1
                }
            }
            return c
        }
    }()

    static func hash(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            let index = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = table[index] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}

enum ModelXML {
    static func parse(_ data: Data) throws -> StickmanUnit {
        let parser = XMLParser(data: data)
        let sink = Sink()
        parser.delegate = sink
        let ok = parser.parse()
        if let message = sink.failure {
            throw ItemLoadError(message)
        }
        if !ok {
            let detail = parser.parserError.map { String(describing: $0) } ?? "unknown"
            throw ItemLoadError("ItemLoader model.xml parse failed: \(detail)")
        }
        guard let name = sink.unitName, !sink.points.isEmpty else {
            throw ItemLoadError("ItemLoader model.xml has no unit name or points")
        }
        if sink.unitType == .bubble, sink.bubble == nil {
            throw ItemLoadError("ItemLoader unit '\(name)' bubble missing meta")
        }
        return StickmanUnit(
            name: name,
            points: sink.points,
            edges: [],
            unitType: sink.unitType,
            bubble: sink.bubble
        )
    }

    /// Writes the item format: base point at the origin, in native unscaled item units.
    static func serialize(_ unit: StickmanUnit, fullName: String) throws -> Data {
        if fullName.isEmpty {
            throw ItemLoadError("ModelXML serialize has empty unit name")
        }
        if unit.scale <= 0 {
            throw ItemLoadError("ModelXML serialize unit '\(unit.name)' scale is \(unit.scale)")
        }
        let base = try unit.basePoint()
        var xml = XMLWrite.header
        xml += "<unit"
        xml += XMLWrite.attr("name", fullName)
        xml += ">\n"
        for point in unit.points {
            xml += try serialize(point, base: base, scale: unit.scale, unitName: unit.name)
        }
        xml += "</unit>\n"
        return try XMLWrite.data(xml)
    }

    private static func serialize(
        _ point: StickmanPoint,
        base: StickmanPoint,
        scale: CGFloat,
        unitName: String
    ) throws -> String {
        var xml = "<point"
        xml += XMLWrite.attr("id", "\(point.id)")
        xml += XMLWrite.attr("x", XMLWrite.float((point.x - base.x) / scale))
        xml += XMLWrite.attr("y", XMLWrite.float((point.y - base.y) / scale))
        if point.isBase {
            xml += XMLWrite.attr("base", "true")
        } else {
            guard let parentId = point.parentId else {
                throw ItemLoadError("ModelXML unit '\(unitName)' point \(point.id) missing par")
            }
            xml += XMLWrite.attr("par", "\(parentId)")
        }
        if point.fixed {
            xml += XMLWrite.attr("fixed", "true")
        }
        xml += XMLWrite.rotationLimits(point.rotationLimits)
        if point.kinematicStart {
            xml += XMLWrite.attr("kinstart", "true")
        }
        if point.kinematicStop {
            xml += XMLWrite.attr("kinstop", "true")
        }
        if point.kinematicStartUp {
            xml += XMLWrite.attr("kinstartup", "true")
        }
        if point.stretchable {
            xml += XMLWrite.attr("stretchable", "true")
        }
        if let name = point.semanticName {
            xml += XMLWrite.attr("name", name)
        }
        switch point.attachable {
        case .none: break
        case .master: xml += XMLWrite.attr("attachable", "master")
        case .slave: xml += XMLWrite.attr("attachable", "slave")
        }
        xml += " />\n"
        return xml
    }

    private final class Sink: NSObject, XMLParserDelegate {
        var unitName: String?
        var unitType: StickmanUnitType = .unit
        var bubble: BubbleMeta?
        var points: [StickmanPoint] = []
        var failure: String?

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes: [String: String] = [:]
        ) {
            if failure != nil { return }
            if elementName == "unit" {
                let name = attributes["name"].map(PackAlias.resolveUnitName)
                unitName = name
                switch attributes["type"] {
                case nil, "", "unit":
                    unitType = .unit
                    bubble = nil
                case "bubble":
                    guard let resolved = name, !resolved.isEmpty else {
                        fail(parser, "ItemLoader bubble unit missing name")
                        return
                    }
                    unitType = .bubble
                    if let meta = attributes["meta"], !meta.isEmpty {
                        do {
                            bubble = try BubbleMeta.parse(encoded: meta, unitName: resolved)
                        } catch {
                            fail(parser, ItemLoadError.text(error))
                        }
                    } else {
                        bubble = .defaults
                    }
                case let other?:
                    fail(parser, "ItemLoader unit '\(name ?? "")' unknown type '\(other)'")
                }
                return
            }
            if elementName != "point" { return }
            guard let idText = attributes["id"], let id = Int(idText) else {
                fail(parser, "ItemLoader point missing id")
                return
            }
            guard let xText = attributes["x"], let x = Double(xText) else {
                fail(parser, "ItemLoader point \(id) missing x")
                return
            }
            guard let yText = attributes["y"], let y = Double(yText) else {
                fail(parser, "ItemLoader point \(id) missing y")
                return
            }
            let limits: RotationLimits?
            do {
                limits = try RotationLimits(minimum: attributes["minRotation"], maximum: attributes["maxRotation"], pointID: id)
            } catch {
                fail(parser, "ItemLoader \(error)")
                return
            }
            let isBase = attributes["base"] == "true"
            let parentId: Int?
            if isBase {
                parentId = nil
            } else {
                guard let parText = attributes["par"], let par = Int(parText) else {
                    fail(parser, "ItemLoader point \(id) missing par")
                    return
                }
                parentId = par
            }
            let attachable: Attachable
            switch attributes["attachable"] {
            case nil: attachable = .none
            case "master": attachable = .master
            case "slave": attachable = .slave
            default:
                fail(parser, "ItemLoader point \(id) attachable '\(attributes["attachable"]!)'")
                return
            }
            points.append(
                StickmanPoint(
                    id: id,
                    x: CGFloat(x),
                    y: CGFloat(y),
                    isBase: isBase,
                    parentId: parentId,
                    attachable: attachable,
                    semanticName: attributes["name"],
                    // Android forces the base unstretchable on load.
                    fixed: attributes["fixed"] == "true",
                    stretchable: !isBase && attributes["stretchable"] == "true",
                    kinematicStart: attributes["kinstart"] == "true",
                    kinematicStop: attributes["kinstop"] == "true",
                    kinematicStartUp: attributes["kinstartup"] == "true",
                    rotationLimits: limits
                )
            )
        }

        private func fail(_ parser: XMLParser, _ message: String) {
            if failure == nil {
                failure = message
            }
            parser.abortParsing()
        }
    }
}

nonisolated private extension Data {
    func u16(_ offset: Int) throws -> UInt16 {
        try require(offset, 2)
        return UInt16(self[offset]) | UInt16(self[offset + 1]) << 8
    }

    func u32(_ offset: Int) throws -> UInt32 {
        try require(offset, 4)
        return UInt32(self[offset])
            | UInt32(self[offset + 1]) << 8
            | UInt32(self[offset + 2]) << 16
            | UInt32(self[offset + 3]) << 24
    }

    func string(_ offset: Int, _ length: Int) throws -> String {
        try require(offset, length)
        guard let s = String(data: subdata(in: offset..<(offset + length)), encoding: .utf8) else {
            throw ZipError(message: "ItemLoader zip name is not UTF-8")
        }
        return s
    }

    func require(_ offset: Int, _ length: Int) throws {
        if offset < 0 || length < 0 || offset + length > count {
            throw ZipError(message: "ItemLoader zip read \(offset)+\(length) out of \(count)")
        }
    }

    mutating func appendU16(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func appendU32(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
