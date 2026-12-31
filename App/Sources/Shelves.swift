import CoreLocation
import Photos
import SwiftUI

/// Как делить альбом на части.
enum Split: String, Codable, CaseIterable, Identifiable {
    case none, months, trips
    var id: String { rawValue }
    var name: String {
        switch self {
        case .none: "Не делить"
        case .months: "По месяцам"
        case .trips: "По годам и странам"
        }
    }
}

/// Один альбом в «Фото»: целый или часть (месяц, поездка).
struct Shelf: Identifiable {
    let id: String
    let album: String
    let title: String
    var photos: [String]
}

/// Дата и место снимка, без самой картинки.
struct Fact {
    let date: Date?
    /// Клетка карты примерно 20 на 20 км: страну спрашиваем один раз на клетку.
    let cell: String?
    let spot: CLLocation?
}

extension Store {
    static let home = "KZ"

    /// Что должно лежать в «Фото». Одно фото бывает и в поездке, и, например, в «Еде».
    func shelves() -> [Shelf] {
        var groups = grouped()
        var result: [Shelf] = []
        // Альбом с тем же именем, собранный самим владельцем через «Люди», точнее догадок Claude.
        for album in memory.albums where album.split == .months {
            guard let own = self.own[album.id] else { continue }
            let guesses = groups[album.id] ?? []
            let sure = own.union(guesses.filter(memory.fixed.contains))
            groups[album.id] = photos.filter { sure.contains($0) && !isOut($0, album.id) }
            let rest = guesses.filter { !sure.contains($0) }
            let other = memory.albums.contains { $0.id == "people" } ? "people" : ""
            groups[other] = (groups[other] ?? []) + rest
        }
        for album in memory.albums {
            let ids = groups[album.id] ?? []
            switch album.split {
            case .none:
                if !ids.isEmpty { result.append(Shelf(id: album.id, album: album.id, title: album.name, photos: ids)) }
            case .months:
                result += part(album, ids) { id in self.facts[id]?.date.map { Self.month.string(from: $0) } ?? "без даты" }
            case .trips:
                result += part(album, trips(album.id, Set(ids))) { self.trip($0) }
            }
        }
        if let ids = groups[""], !ids.isEmpty { result.append(Shelf(id: "", album: "", title: "Без альбома", photos: ids)) }
        return result
    }

    /// Поездка — всё, что снято за границей, плюс то, что Claude назвал путешествием.
    private func trips(_ album: String, _ named: Set<String>) -> [String] {
        photos.filter { id in
            if named.contains(id) { return true }
            guard let country = country(id), !country.isEmpty, country != Self.home else { return false }
            return !isOut(id, album)
        }
    }

    private func trip(_ id: String) -> String {
        let year = facts[id]?.date.map { Self.year.string(from: $0) } ?? "Без даты"
        let code = country(id) ?? near(id) ?? ""
        return year + " " + (Self.short[code] ?? Locale(identifier: "ru_RU").localizedString(forRegionCode: code) ?? "страна неизвестна")
    }

    private static let short = ["US": "США", "AE": "ОАЭ", "GB": "Великобритания", "CZ": "Чехия"]

    func country(_ id: String) -> String? { facts[id]?.cell.flatMap { memory.countries[$0] } }

    /// У фото нет места: берём страну ближайшего по времени снимка, но не дальше полутора суток.
    private func near(_ id: String) -> String? {
        guard let date = facts[id]?.date, let index = order[id] else { return nil }
        var best: (TimeInterval, String)?
        for step in [-1, 1] {
            var at = index + step
            while photos.indices.contains(at) {
                guard let other = facts[photos[at]]?.date else { break }
                let gap = abs(other.timeIntervalSince(date))
                if gap > 36 * 3600 || gap >= best?.0 ?? .infinity { break }
                if let found = country(photos[at]), !found.isEmpty { best = (gap, found); break }
                at += step
            }
        }
        return best?.1
    }

    private func part(_ album: Album, _ ids: [String], by name: (String) -> String) -> [Shelf] {
        var found: [String: [String]] = [:]
        for id in ids { found[name(id), default: []].append(id) }
        return found.sorted { $0.key > $1.key }.map {
            Shelf(id: album.id + "/" + $0.key, album: album.id, title: album.split == .months ? "\(album.name) \($0.key)" : $0.key, photos: $0.value)
        }
    }

    /// Подряд идущие снимки одного месяца, новые сверху.
    func months(_ ids: [String]) -> [Batch] {
        var names: [String] = []
        var found: [String: [String]] = [:]
        for id in ids {
            let name = facts[id]?.date.map { Self.title.string(from: $0).capitalized } ?? "Без даты"
            if found[name] == nil { names.append(name) }
            found[name, default: []].append(id)
        }
        return names.map { Batch(id: $0, title: $0, photos: found[$0] ?? []) }
    }

    func isOut(_ id: String, _ album: String) -> Bool { memory.out.contains(album + "|" + id) }

    /// Ручной перенос сильнее любых догадок.
    func move(_ id: String, from old: String?, to new: String) {
        if let old { memory.out.insert(old + "|" + id) }
        memory.out.remove(new + "|" + id)
        memory.fixed.insert(id)
        memory.labels[id] = new
    }

    private static func format(_ pattern: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = pattern
        return formatter
    }
    /// Год и номер месяца впереди, чтобы в «Фото» альбомы стояли по порядку.
    private static let month = format("yyyy-MM LLLL")
    private static let title = format("LLLL yyyy")
    private static let year = format("yyyy")
}

/// Узнаёт страны по координатам. Спрашивает службу карт Apple, не наш сервер.
@MainActor
final class Places: ObservableObject {
    @Published private(set) var left = 0
    private var task: Task<Void, Never>?

    func resolve(_ store: Store) async {
        if let task { return await task.value }
        let new = Task { await run(store) }
        task = new
        await new.value
        task = nil
    }

    private func run(_ store: Store) async {
        var spots: [String: CLLocation] = [:]
        for fact in store.facts.values {
            if let cell = fact.cell, let spot = fact.spot, store.memory.countries[cell] == nil { spots[cell] = spot }
        }
        left = spots.count
        defer { left = 0 }
        let coder = CLGeocoder()
        var misses = 0
        for (cell, spot) in spots {
            do {
                let found = try await coder.reverseGeocodeLocation(spot)
                store.memory.countries[cell] = found.first?.isoCountryCode ?? ""
                misses = 0
            } catch let error as CLError where error.code == .geocodeFoundNoResult {
                store.memory.countries[cell] = ""
            } catch {
                // Нет сети или Apple просит подождать: клетка останется на следующий раз.
                misses += 1
                if misses == 3 { return }
                try? await Task.sleep(for: .seconds(20))
            }
            left -= 1
            try? await Task.sleep(for: .milliseconds(1100))
        }
    }
}
