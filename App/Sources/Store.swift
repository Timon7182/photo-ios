import Photos
import SwiftUI

struct Album: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var name: String
    var hint = ""
    var split = Split.none
}

/// Всё, что приложение помнит между запусками. Сами фото здесь не хранятся, только их номера в медиатеке.
struct Memory: Codable {
    var code = ""
    var albums = Album.starter
    /// Папки и альбомы в «Фото», которые создало приложение.
    var folder: String?
    var folders: [String: String] = [:]
    var collections: [String: String] = [:]
    /// Фото → альбом. Пустая строка: разобрано, но альбом не подошёл.
    var labels: [String: String] = [:]
    /// Что уже лежит в каждом нашем альбоме.
    var placed: [String: Set<String>] = [:]
    /// Перенесено руками, и откуда именно убрано («альбом|фото»).
    var fixed: Set<String> = []
    var out: Set<String> = []
    /// Клетка карты → код страны.
    var countries: [String: String] = [:]
    var kept: Set<String> = []
    var trash: [String] = []
}

extension Album {
    static let shots = "shots"
    static let docs = "docs"
    static let junk = "junk"

    static let starter = [
        Album(id: "kid", name: "Малыш", hint: "маленькая девочка до двух лет: одна или с родными", split: .months),
        Album(id: "people", name: "Семья и люди", hint: "портреты, селфи, друзья, праздники, старшие дети"),
        Album(id: "travel", name: "Путешествия", hint: "достопримечательности, отели, самолёты, города", split: .trips),
        Album(id: "food", name: "Еда", hint: "блюда, напитки, кафе"),
        Album(id: docs, name: "Документы и чеки", hint: "бумаги, чеки, карты, справки"),
        Album(id: shots, name: "Скриншоты", hint: "снимки экрана"),
        Album(id: "work", name: "Работа", hint: "офис, встречи, доски, объекты, ноутбук"),
        Album(id: "cars", name: "Машины", hint: "автомобили, салон, номера, ремонт"),
        Album(id: "nature", name: "Природа", hint: "пейзажи, горы, животные, закаты"),
        Album(id: "memes", name: "Мемы", hint: "картинки с шутками, открытки, картинки из интернета"),
        Album(id: junk, name: "Мусор", hint: "размытое, тёмное, палец в кадре, случайный снимок"),
    ]
}

@MainActor
final class Store: ObservableObject {
    @Published var memory: Memory { didSet { saveSoon() } }
    @Published var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    /// Все фото, новые сверху.
    @Published private(set) var photos: [String] = []

    private(set) var facts: [String: Fact] = [:]
    private(set) var order: [String: Int] = [:]
    /// Фото из альбома владельца с тем же названием, собранного через «Люди».
    private(set) var own: [String: Set<String>] = [:]

    private let file = URL.applicationSupportDirectory.appending(path: "memory.json")
    private var saving: Task<Void, Never>?

    init() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        memory = (try? JSONDecoder().decode(Memory.self, from: Data(contentsOf: file))) ?? Memory()
        reload()
    }

    func reload() {
        access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard access == .authorized || access == .limited else { return }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let found = PHAsset.fetchAssets(with: .image, options: options)
        var ids: [String] = []
        ids.reserveCapacity(found.count)
        var facts: [String: Fact] = [:]
        found.enumerateObjects { asset, _, _ in
            let spot = asset.location
            let cell = spot.map { "\(Int(($0.coordinate.latitude * 5).rounded())),\(Int(($0.coordinate.longitude * 5).rounded()))" }
            facts[asset.localIdentifier] = Fact(date: asset.creationDate, cell: cell, spot: spot)
            ids.append(asset.localIdentifier)
        }
        self.facts = facts
        order = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        own = Library.own(memory.albums.filter { $0.split == .months }, except: Set(memory.collections.values))
        photos = ids
        let alive = Set(ids)
        if memory.trash.contains(where: { !alive.contains($0) }) {
            memory.trash.removeAll { !alive.contains($0) }
        }
    }

    func askAccess() async {
        access = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        reload()
        #if DEBUG
        // Только для проверки в симуляторе: альбом «Малыш», будто его собрал владелец. В .ipa этого кода нет.
        if ProcessInfo.processInfo.environment["FOTO_OWN_ALBUM"] != nil {
            let ids = Array(photos.prefix(2))
            try? await PHPhotoLibrary.shared().performChanges {
                PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "Малыш")
                    .addAssets(PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil))
            }
            reload()
        }
        #endif
    }

    var unsorted: [String] { photos.filter { memory.labels[$0] == nil } }

    /// Фото по альбомам, одним проходом. Ключ "" — без альбома.
    func grouped() -> [String: [String]] {
        let known = Set(memory.albums.map(\.id))
        var result: [String: [String]] = [:]
        for id in photos {
            guard let label = memory.labels[id] else { continue }
            result[known.contains(label) ? label : "", default: []].append(id)
        }
        return result
    }

    private func saveSoon() {
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { saveNow() }
        }
    }

    func saveNow() {
        try? JSONEncoder().encode(memory).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
