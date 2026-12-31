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
        let waiting = shelves.filter { !$0.album.isEmpty }.reduce(0) { sum, shelf in
            let there = store.memory.placed[shelf.id] ?? []
            return sum + shelf.photos.filter { !there.contains($0) }.count
        }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if sorter.running { progress } else if left > 0 { offer(left) }
                    if let error = sorter.error { Text(error).font(.system(size: 15)).foregroundStyle(Color.coral) }
                    if waiting > 0, !sorter.running {
                        Button(applying ? "Раскладываю…" : "Разложить в «Фото»: \(waiting)") { apply() }
                            .buttonStyle(Pill(fill: .ink)).disabled(applying)
                    }
                    if places.left > 0 {
                        Text("Узнаю страны по местам съёмки, осталось \(places.left)").font(.system(size: 15)).foregroundStyle(Color.quiet)
                    }
                    if let note { Text(note).font(.system(size: 15)).foregroundStyle(Color.quiet) }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 18) {
                        ForEach(store.memory.albums) { album in
                            let parts = shelves.filter { $0.album == album.id }
                            if !parts.isEmpty { cover(album.name, album.id, parts) }
                        }
                        let rest = shelves.filter { $0.album.isEmpty }
                        if !rest.isEmpty { cover("Без альбома", "", rest) }
                    }
                }
                .padding(18)
            }
            .navigationTitle("Альбомы")
            .task(id: store.photos.count) { await places.resolve(store) }
            .navigationDestination(for: String.self) { AlbumScreen(album: $0) }
        }
    }

    private func offer(_ left: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(photosWord(left)).font(.round(34, .bold))
            Text("ещё не разобрано").font(.system(size: 17)).foregroundStyle(Color.quiet)
            if left > 200 {
                Button("Попробовать на 200") { sorter.start(store, limit: 200) }.buttonStyle(Pill())
                Button("Разобрать все") { sorter.start(store, limit: nil) }.buttonStyle(Pill(fill: .white, text: .leaf))
            } else {
                Button("Разобрать") { sorter.start(store, limit: nil) }.buttonStyle(Pill())
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.leafSoft, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(sorter.done) из \(sorter.total)").font(.round(34, .bold)).monospacedDigit()
            ProgressView(value: Double(min(sorter.done, sorter.total)), total: Double(max(sorter.total, 1)))
            TimelineView(.periodic(from: sorter.started, by: 5)) { _ in
                Text(remaining + "Не закрывай приложение и не блокируй экран: в фоне iPhone ставит разбор на паузу. Разобранное не потеряется.")
                    .font(.system(size: 15)).foregroundStyle(Color.quiet)
            }
            Button("Остановить") { sorter.stop() }.buttonStyle(Pill(fill: .white, text: .ink))
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.leafSoft, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var remaining: String {
        guard sorter.done >= 60 else { return "" }
        let minutes = Date().timeIntervalSince(sorter.started) / Double(sorter.done) * Double(sorter.total - sorter.done) / 60
        return "Осталось около \(max(1, Int(minutes.rounded(.up)))) мин. "
    }

    private func cover(_ name: String, _ id: String, _ parts: [Shelf]) -> some View {
        NavigationLink(value: id) {
            VStack(alignment: .leading, spacing: 4) {
                Color.soft.aspectRatio(1, contentMode: .fit)
                    .overlay { Photo(id: parts[0].photos[0], side: 500).allowsHitTesting(false) }
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                Text(name).font(.round(16)).lineLimit(1).padding(.top, 4)
                Text("\(parts.reduce(0) { $0 + $1.photos.count })").font(.system(size: 14)).foregroundStyle(Color.quiet)
            }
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
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(parts) { part in
                    Section {
                        ForEach(part.photos, id: \.self) { id in
                            Button { if picked.remove(id) == nil { picked.insert(id) } } label: {
                                Tile(id: id).modifier(Mark(on: picked.contains(id)))
                            }
                            .buttonStyle(.plain).accessibilityIdentifier("tile")
                        }
                    } header: {
                        if part.id.contains("/") {
                            Text("\(part.title), \(part.photos.count)").font(.round(18))
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
                        }
                    }
                }
            }
            .padding(12)
        }
        .navigationTitle(store.memory.albums.first { $0.id == album }?.name ?? "Без альбома")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if picked.isEmpty {
                Text("Нажми на фото, чтобы перенести в другой альбом").font(.system(size: 14)).foregroundStyle(Color.quiet)
                    .padding(10).frame(maxWidth: .infinity).background(.white)
            } else {
                Menu {
                    ForEach(store.memory.albums.filter { $0.id != album }) { target in
                        Button(target.name) {
                            for id in picked { store.move(id, from: album, to: target.id) }
                            picked = []
                        }
                    }
                } label: {
                    Text("Перенести \(picked.count)").font(.round(17)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 54).background(Color.leaf, in: Capsule())
                }
                .padding(.horizontal, 18).padding(.vertical, 10).background(.white)
            }
        }
    }
}

struct Mark: ViewModifier {
    let on: Bool
    var color = Color.leaf
    func body(content: Content) -> some View {
        content
            .overlay {
                if on { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(color, lineWidth: 4) }
            }
            .overlay(alignment: .topTrailing) {
                if on { Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(.white, color).padding(8) }
            }
    }
}
