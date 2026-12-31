import SwiftUI

struct SortScreen: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var sorter: Sorter
    @EnvironmentObject private var places: Places
    @State private var applying = false
    @State private var note: String?

    var body: some View {
        let shelves = store.shelves()
        let left = store.unsorted.count
        // Одно фото может идти в два альбома, считаем его один раз.
        let waiting = shelves.filter { !$0.album.isEmpty }.reduce(into: Set<String>()) { all, shelf in
            all.formUnion(Set(shelf.photos).subtracting(store.memory.placed[shelf.id] ?? []))
        }.count
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 12) {
                        if sorter.running { progress } else {
                            if left > 0 { offer(left) }
                            if waiting > 0 {
                                ActionButton(applying ? "Раскладываю…" : "Разложить в «Фото»: \(waiting)", left > 0 ? .second : .main, action: apply)
                                    .disabled(applying)
                            }
                        }
                        if let error = sorter.error { Text(error).foregroundStyle(.red) }
                        if places.left > 0 { Text("Определяю страны, осталось \(places.left)").foregroundStyle(.secondary) }
                        if let note { Text(note).foregroundStyle(.secondary) }
                    }
                    .font(.subheadline)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 20) {
                        ForEach(store.memory.albums) { album in
                            let parts = shelves.filter { $0.album == album.id }
                            if !parts.isEmpty { cover(album.name, album.id, parts) }
                        }
                        let rest = shelves.filter { $0.album.isEmpty }
                        if !rest.isEmpty { cover("Без альбома", "", rest) }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .navigationTitle("Альбомы")
            .toolbar {
                if !sorter.running {
                    ToolbarItem(placement: .primaryAction) { NavigationLink("Выбрать") { PickScreen() } }
                }
            }
            .task(id: store.photos.count) { await places.resolve(store) }
            .navigationDestination(for: String.self) { AlbumScreen(album: $0) }
        }
    }

    @ViewBuilder private func offer(_ left: Int) -> some View {
        Text("Не разобрано: \(photosWord(left))").foregroundStyle(.secondary)
        ActionButton(left > 200 ? "Разобрать все" : "Разобрать") { sorter.start(store) }
        if left > 200 { ActionButton("Попробовать на 200", .second) { sorter.start(store, limit: 200) } }
    }

    @ViewBuilder private var progress: some View {
        HStack {
            Text("\(sorter.done) из \(sorter.total)").font(.headline).monospacedDigit()
            Spacer()
            Button("Остановить") { sorter.stop() }.frame(minHeight: 44)
        }
        ProgressView(value: Double(min(sorter.done, sorter.total)), total: Double(max(sorter.total, 1)))
        TimelineView(.periodic(from: sorter.started, by: 5)) { _ in
            Text(remaining + "Не блокируй экран, разобранное сохраняется.").foregroundStyle(.secondary)
        }
    }

    private var remaining: String {
        guard sorter.done >= 60 else { return "" }
        let minutes = Date().timeIntervalSince(sorter.started) / Double(sorter.done) * Double(sorter.total - sorter.done) / 60
        return "Осталось около \(max(1, Int(minutes.rounded(.up)))) мин. "
    }

    private func cover(_ name: String, _ id: String, _ parts: [Shelf]) -> some View {
        NavigationLink(value: id) {
            VStack(alignment: .leading, spacing: 2) {
                Color(.secondarySystemBackground).aspectRatio(1, contentMode: .fit)
                    .overlay { Photo(id: parts[0].photos[0], side: 500).allowsHitTesting(false) }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.bottom, 4)
                Text(name).lineLimit(1)
                Text(parts.reduce(0) { $0 + $1.photos.count }, format: .number).foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
        .buttonStyle(.plain).accessibilityIdentifier("album-\(id)")
    }

    private func apply() {
        applying = true
        note = nil
        Task {
            do {
                await places.resolve(store)
                let count = try await Library.apply(store)
                note = "Готово, \(photosWord(count)) в альбомах. Они в «Фото», папка «Фоторазбор»."
                #if DEBUG
                note = (note ?? "") + "\n" + Library.audit()
                #endif
            } catch { note = error.localizedDescription }
            store.saveNow()
            applying = false
        }
    }
}

struct AlbumScreen: View {
    let album: String
    @EnvironmentObject private var store: Store
    @State private var picked: Set<String> = []

    var body: some View {
        let parts = store.shelves().filter { $0.album == album }
            .map { Batch(id: $0.id, title: $0.id.contains("/") ? $0.title : "", photos: $0.photos) }
        PhotoGrid(parts: parts, picked: $picked)
            .navigationTitle(store.memory.albums.first { $0.id == album }?.name ?? "Без альбома")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(picked.isEmpty ? .visible : .hidden, for: .tabBar)
            .safeAreaInset(edge: .bottom) { PickBar(picked: $picked, album: album) }
    }
}
