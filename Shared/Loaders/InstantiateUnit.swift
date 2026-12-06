import CoreGraphics
import Foundation

enum InstantiateUnit {
    static func insert(
        item: Item,
        into scene: inout StickmanScene,
        assets: UnitAssets,
        frameIndices: [Int]
    ) throws -> String {
        if frameIndices.isEmpty {
            throw SceneLoadError(message: "InstantiateUnit no target frames")
        }
        let zip = try Manifest.shared.itemZip(fullname: item.makeFullName())
        try assets.loadItemFromArchive(
            zip,
            entryName: UnitAssets.atiEntryName(packName: item.packName, systemName: item.systemName),
            forceReload: false
        )
        let model = try ItemLoader.load(zip: zip, into: assets)
        var scale = item.scale
        if try ZipStore.namesThrowing(in: zip).contains("meta.txt") {
            let atiScale = try ItemMeta.scale(from: try ZipStore.dataThrowing(named: "meta.txt", in: zip))
            if atiScale > 0.01 {
                scale = atiScale
            }
        }
        var existing: [String] = []
        for index in frameIndices {
            if index < 0 || index >= scene.frames.count {
                throw SceneLoadError(message: "InstantiateUnit frame \(index) out of \(scene.frames.count)")
            }
            existing.append(contentsOf: scene.frames[index].units.map(\.name))
        }
        let resolved = try UnitName.unique(base: model.name, existing: existing)
        let wherePoint = CGPoint(x: scene.width / 2, y: scene.height / 2)
        for index in frameIndices {
            if index < 0 || index >= scene.frames.count {
                throw SceneLoadError(message: "InstantiateUnit frame \(index) out of \(scene.frames.count)")
            }
            try scene.frames[index].addCopy(model, name: resolved, at: wherePoint, scale: scale)
            try matchPreviousLayer(scene: &scene, destinationIndex: index, insertedName: resolved)
        }
        return resolved
    }

    private static func matchPreviousLayer(
        scene: inout StickmanScene,
        destinationIndex: Int,
        insertedName: String
    ) throws {
        let itemName = UnitAssets.removeNumber(insertedName)
        guard let reference = nearestPreviousOrderContainingItem(
            scene: scene,
            destinationIndex: destinationIndex,
            itemName: itemName
        ) else {
            return
        }
        let referenceOrder = reference.sorted {
            if $0.arrange != $1.arrange { return $0.arrange < $1.arrange }
            return $0.name < $1.name
        }
        var referenceIndex = -1
        for (index, candidate) in referenceOrder.enumerated()
        where UnitAssets.removeNumber(candidate.name) == itemName {
            if referenceIndex < 0 {
                referenceIndex = index
            } else {
                let selectedNumber = try UnitName.number(referenceOrder[referenceIndex].name)
                if try UnitName.number(candidate.name) >= selectedNumber {
                    referenceIndex = index
                }
            }
        }
        if referenceIndex < 0 {
            throw SceneLoadError(message: "Reference frame does not contain \(itemName)")
        }

        let destinationOrder = scene.frames[destinationIndex].units.sorted {
            if $0.arrange != $1.arrange { return $0.arrange < $1.arrange }
            return $0.name < $1.name
        }
        var targetIndex: Int?
        if referenceIndex > 0 {
            for index in stride(from: referenceIndex - 1, through: 0, by: -1) {
                if let neighborIndex = destinationOrder.firstIndex(where: {
                    $0.name == referenceOrder[index].name
                }) {
                    targetIndex = neighborIndex + 1
                    break
                }
            }
        }
        if targetIndex == nil {
            for index in (referenceIndex + 1)..<referenceOrder.count {
                if let neighborIndex = destinationOrder.firstIndex(where: {
                    $0.name == referenceOrder[index].name
                }) {
                    targetIndex = neighborIndex
                    break
                }
            }
        }
        let resolvedIndex = targetIndex ?? min(referenceIndex, destinationOrder.count - 1)
        try scene.frames[destinationIndex].moveToDrawOrderIndex(
            unitNamed: insertedName,
            newIndex: resolvedIndex
        )
    }

    private static func nearestPreviousOrderContainingItem(
        scene: StickmanScene,
        destinationIndex: Int,
        itemName: String
    ) -> [StickmanUnit]? {
        guard destinationIndex > 0 else { return nil }
        for index in stride(from: destinationIndex - 1, through: 0, by: -1) {
            let units = scene.frames[index].units
            if units.contains(where: { UnitAssets.removeNumber($0.name) == itemName }) {
                return units
            }
        }
        return nil
    }
}
