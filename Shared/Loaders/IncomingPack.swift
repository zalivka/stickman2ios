import Foundation

/// Android `EntryActivity.processPack`: copy a user `.atp` to `{mSysName}.atp` after it parses.
nonisolated enum IncomingPack {
    enum Failure: Error, CustomStringConvertible {
        case rejected(String)
        case packLimitReached(used: Int, max: Int)

        var description: String {
            switch self {
            case .rejected(let message):
                return message
            case .packLimitReached(_, let max):
                return "Free version is limited to \(max) imported packs. Delete a pack or upgrade to Pro."
            }
        }
    }

    static func importURL(_ url: URL) async throws -> Pack {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let enforceLimit = await MainActor.run { AppSettings.limitProjectSlots }
        var label = url.lastPathComponent
        do {
            let pack = try install(url, label: &label, enforceLimit: enforceLimit)
            _ = await Manifest.shared.requestReloadPack(pack.name)
            guard Manifest.shared.pack(named: pack.name) != nil else {
                throw Failure.rejected("Could not install \(pack.name): the pack did not load")
            }
            NotificationCenter.default.post(name: .installedPacksDidChange, object: nil)
            return pack
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.rejected(installMessage(label, error))
        }
    }

    private static func install(_ url: URL, label: inout String, enforceLimit: Bool) throws -> Pack {
        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        } catch {
            throw ZipError(message: "could not read the file: \(error)")
        }
        if values.isDirectory == true {
            throw ZipError(message: "this file is a directory")
        }
        let size = values.fileSize ?? 0
        if size <= 0 || size > InstalledPacks.maxFileBytes {
            throw ZipError(message: "this file is \(size) bytes")
        }
        let zip: Data
        do {
            zip = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw ZipError(message: "could not read the file: \(error)")
        }
        if !ZipStore.isArchive(zip) {
            throw ZipError(message: "this file is not a zip")
        }
        let index = try ZipStore.indexThrowing(in: zip)
        if !index.contains("meta.txt") {
            throw ZipError(message: "missing meta.txt")
        }
        let meta = try PackMeta.parse(
            index.dataThrowing(named: "meta.txt"),
            source: "\(label)/meta.txt"
        )
        label = meta.mSysName
        if !InstalledPacks.isPackSysName(meta.mSysName) {
            throw ZipError(message: "mSysName '\(meta.mSysName)' is not a pack name")
        }
        if InstalledPacks.isBundledName(meta.mSysName) {
            throw ZipError(message: "that pack is already in the app")
        }
        if enforceLimit,
           let maxPacks = FreeLimits.maxInstalledPacks,
           !InstalledPacks.canInstall(sysName: meta.mSysName, maxPacks: maxPacks)
        {
            throw Failure.packLimitReached(used: InstalledPacks.count(), max: maxPacks)
        }
        let pack = try Manifest.validateUserPack(index: index, packName: meta.mSysName)
        try commit(zip, sysName: meta.mSysName)
        return pack
    }

    /// Write `~{sys}.atp`, parse it back, then replace `{sys}.atp`. The previous file stays until the replacement parses.
    private static func commit(_ zip: Data, sysName: String) throws {
        let fm = FileManager.default
        let dir = InstalledPacks.directory()
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            throw ZipError(message: "could not save the pack: \(error)")
        }
        let temp = dir.appendingPathComponent("~\(sysName).\(InstalledPacks.ext)")
        let dest = InstalledPacks.file(sysName: sysName)
        let backup = dir.appendingPathComponent("\(sysName).\(InstalledPacks.ext).bak")
        do {
            try zip.write(to: temp, options: .atomic)
            let written = try InstalledPacks.read(temp, packName: sysName)
            let writtenIndex = try ZipStore.indexThrowing(in: written)
            _ = try Manifest.parsePack(index: writtenIndex, packName: sysName)
        } catch {
            try? fm.removeItem(at: temp)
            throw error
        }
        if fm.fileExists(atPath: backup.path) {
            try? fm.removeItem(at: backup)
        }
        let hadPrevious = fm.fileExists(atPath: dest.path)
        if hadPrevious {
            do {
                try fm.moveItem(at: dest, to: backup)
            } catch {
                try? fm.removeItem(at: temp)
                throw ZipError(message: "could not save the pack: \(error)")
            }
        }
        do {
            try fm.moveItem(at: temp, to: dest)
            let final = try InstalledPacks.read(dest, packName: sysName)
            _ = try ZipStore.indexThrowing(in: final)
            if hadPrevious {
                try? fm.removeItem(at: backup)
            }
        } catch {
            if fm.fileExists(atPath: dest.path) {
                try? fm.removeItem(at: dest)
            }
            if hadPrevious, fm.fileExists(atPath: backup.path) {
                try? fm.moveItem(at: backup, to: dest)
            }
            if fm.fileExists(atPath: temp.path) {
                try? fm.removeItem(at: temp)
            }
            throw error
        }
    }

    private static func installMessage(_ label: String, _ error: Error) -> String {
        let text = ItemLoadError.text(error)
        if text.contains("password-protected") {
            return "Could not install \(label): this pack is password-protected."
        }
        return "Could not install \(label): \(text)"
    }
}
