import Photos
import UIKit

/// Всё, что меняет или читает медиатеку.
enum Library {
    static func asset(_ id: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
    }

    /// Копия нужного размера. Если оригинал в iCloud, система докачает сама; через 25 секунд сдаёмся.
    static func image(_ asset: PHAsset, side: CGFloat, fill: Bool = false) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        let once = Once()
        return await withCheckedContinuation { done in
            let request = PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: side, height: side),
                contentMode: fill ? .aspectFill : .aspectFit, options: options
            ) { image, _ in
                if once.first() { done.resume(returning: image) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 25) {
                guard once.first() else { return }
                PHImageManager.default().cancelImageRequest(request)
                done.resume(returning: nil)
            }
        }
    }

    /// Альбомы, которые владелец собрал сам, по совпадению названия.
    static func own(_ albums: [Album], except ours: Set<String>) -> [String: Set<String>] {
        var result: [String: Set<String>] = [:]
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil).enumerateObjects { found, _, _ in
            guard !ours.contains(found.localIdentifier), let title = found.localizedTitle?.trimmingCharacters(in: .whitespaces),
                  let album = albums.first(where: { $0.name.caseInsensitiveCompare(title) == .orderedSame }) else { return }
            var ids: Set<String> = []
            PHAsset.fetchAssets(in: found, options: nil).enumerateObjects { asset, _, _ in ids.insert(asset.localIdentifier) }
            if !ids.isEmpty { result[album.id, default: []].formUnion(ids) }
        }
        return result
    }

    /// Раскладывает фото по альбомам в папке «Фоторазбор». Оригиналы остаются в общей плёнке.
    @MainActor
    static func apply(_ store: Store) async throws -> Int {
        let shelves = store.shelves().filter { !$0.album.isEmpty }
        var moved: Set<String> = []
        for shelf in shelves {
            let wanted = Set(shelf.photos)
            var target = store.memory.collections[shelf.id].flatMap(collection)
            // Альбом удалили в «Фото» руками: собираем заново целиком.
            let before = target == nil ? [] : store.memory.placed[shelf.id] ?? []
            if target == nil {
                guard let album = store.memory.albums.first(where: { $0.id == shelf.album }) else { continue }
                let parent = album.split == .none ? try await root(store) : try await folder(album, store)
                let id = Box()
                try await PHPhotoLibrary.shared().performChanges {
                    let new = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: shelf.title)
                    id.value = new.placeholderForCreatedAssetCollection.localIdentifier
                    PHCollectionListChangeRequest(for: parent)?
                        .addChildCollections([new.placeholderForCreatedAssetCollection] as NSArray)
                }
                store.memory.collections[shelf.id] = id.value
                target = collection(id.value)
            }
            guard let target else { throw Trouble.album(shelf.title) }
            let add = shelf.photos.filter { !before.contains($0) }
            // Убираем только то, что сами сюда положили.
            let remove = before.subtracting(wanted)
            if add.isEmpty && remove.isEmpty && target.localizedTitle == shelf.title { continue }
            try await PHPhotoLibrary.shared().performChanges {
                let change = PHAssetCollectionChangeRequest(for: target)
                change?.title = shelf.title
                change?.addAssets(PHAsset.fetchAssets(withLocalIdentifiers: add, options: nil))
                change?.removeAssets(PHAsset.fetchAssets(withLocalIdentifiers: Array(remove), options: nil))
            }
            store.memory.placed[shelf.id] = wanted
            moved.formUnion(add)
        }
        // Части, которые опустели или больше не нужны (месяц, страна, удалённый альбом).
        let live = Set(shelves.map(\.id))
        let stale = store.memory.collections.filter { !live.contains($0.key) }
        if !stale.isEmpty {
            try await delete(albums: Array(stale.values), folders: [])
            for key in stale.keys { store.memory.collections[key] = nil; store.memory.placed[key] = nil }
        }
        return moved.count
    }

    #if DEBUG
    /// Для проверки: что на самом деле лежит в медиатеке.
    static func audit() -> String {
        var lines: [String] = []
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil).enumerateObjects { album, _, _ in
            lines.append("\(album.localizedTitle ?? "?")=\(PHAsset.fetchAssets(in: album, options: nil).count)")
        }
        var folders = 0
        PHCollectionList.fetchCollectionLists(with: .folder, subtype: .any, options: nil).enumerateObjects { _, _, _ in folders += 1 }
        var system = 0
        if let first = PHAsset.fetchAssets(with: .image, options: nil).firstObject {
            system = PHAssetCollection.fetchAssetCollectionsContaining(first, with: .smartAlbum, options: nil).count
        }
        return "AUDIT альбомов \(lines.count), папок \(folders), системных у фото \(system): " + lines.joined(separator: "; ")
    }
    #endif

    /// Удаляет альбомы, созданные приложением. Фото не трогает.
    @MainActor
    static func removeAlbums(_ store: Store) async throws {
        try await delete(albums: Array(store.memory.collections.values),
                         folders: Array(store.memory.folders.values) + [store.memory.folder].compactMap { $0 })
        store.memory.collections = [:]
        store.memory.folders = [:]
        store.memory.folder = nil
        store.memory.placed = [:]
    }

    private static func delete(albums: [String], folders: [String]) async throws {
        let albums = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: albums, options: nil)
        let folders = PHCollectionList.fetchCollectionLists(withLocalIdentifiers: folders, options: nil)
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest.deleteAssetCollections(albums)
            PHCollectionListChangeRequest.deleteCollectionLists(folders)
        }
    }

    /// iPhone сам показывает подтверждение. Удалённое 30 дней лежит в «Недавно удалённых».
    static func delete(_ ids: [String]) async throws {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets) }
    }

    private static func collection(_ id: String) -> PHAssetCollection? {
        PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
    }

    @MainActor
    private static func root(_ store: Store) async throws -> PHCollectionList {
        if let old = list(store.memory.folder) { return old }
        let new = try await create("Фоторазбор", in: nil)
        store.memory.folder = new.localIdentifier
        return new
    }

    @MainActor
    private static func folder(_ album: Album, _ store: Store) async throws -> PHCollectionList {
        if let old = list(store.memory.folders[album.id]) { return old }
        let new = try await create(album.name, in: root(store))
        store.memory.folders[album.id] = new.localIdentifier
        return new
    }

    private static func list(_ id: String?) -> PHCollectionList? {
        guard let id else { return nil }
        return PHCollectionList.fetchCollectionLists(withLocalIdentifiers: [id], options: nil).firstObject
    }

    private static func create(_ title: String, in parent: PHCollectionList?) async throws -> PHCollectionList {
        let id = Box()
        try await PHPhotoLibrary.shared().performChanges {
            let new = PHCollectionListChangeRequest.creationRequestForCollectionList(withTitle: title)
            id.value = new.placeholderForCreatedCollectionList.localIdentifier
            if let parent {
                PHCollectionListChangeRequest(for: parent)?.addChildCollections([new.placeholderForCreatedCollectionList] as NSArray)
            }
        }
        guard let new = list(id.value) else { throw Trouble.album(title) }
        return new
    }
}

/// Значение, которое заполняется внутри блока изменений медиатеки.
private final class Box: @unchecked Sendable { var value = "" }

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false
    func first() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if used { return false }
        used = true
        return true
    }
}

enum Trouble: LocalizedError {
    case album(String), server(String), code, offline
    var errorDescription: String? {
        switch self {
        case .album(let name): "Не получилось создать альбом «\(name)»"
        case .server(let text): text
        case .code: "Код не подошёл"
        case .offline: "Нет связи с сервером. Разобранное сохранено, продолжи позже."
        }
    }
}
