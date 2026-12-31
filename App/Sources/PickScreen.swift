import Photos
import SwiftUI

/// Часть сетки с общим заголовком: месяц или поездка.
struct Batch: Identifiable {
    let id: String
    let title: String
    let photos: [String]
}

/// Сетка с выбором: по одному, целой частью или всё сразу.
struct PhotoGrid: View {
    let parts: [Batch]
    @Binding var picked: Set<String>

    var body: some View {
        let all = parts.flatMap(\.photos)
        let full = !all.isEmpty && picked.count == all.count
        ScrollView {
            LazyVGrid(columns: Tile.columns, spacing: 2) {
                ForEach(parts) { part in
                    Section {
                        ForEach(part.photos, id: \.self) { id in
                            Button { if picked.remove(id) == nil { picked.insert(id) } } label: {
                                Tile(id: id, picked: picked.contains(id))
                            }
                            .buttonStyle(.plain).accessibilityIdentifier("tile")
                        }
                    } header: {
                        if !part.title.isEmpty { header(part) }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(full ? "Снять все" : "Выбрать все") { picked = full ? [] : Set(all) }.disabled(all.isEmpty)
            }
        }
    }

    private func header(_ part: Batch) -> some View {
        let full = part.photos.allSatisfy(picked.contains)
        return HStack {
            Text(part.title).font(.headline)
            Text(part.photos.count, format: .number).foregroundStyle(.secondary)
            Spacer()
            Button(full ? "Снять" : "Выбрать") {
                if full { picked.subtract(part.photos) } else { picked.formUnion(part.photos) }
            }
            .frame(minHeight: 44)
        }
        .font(.subheadline).padding(.horizontal, 16).padding(.top, 8)
    }
}

/// Что сделать с выбранными.
struct PickBar: View {
    @Binding var picked: Set<String>
    /// Из какого альбома выбирали; nil — из всей плёнки.
    var album: String?
    var sort: (() -> Void)?
    @EnvironmentObject private var store: Store
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 8) {
            if let error { Text(error).font(.footnote).foregroundStyle(.red).padding(10).floating() }
            if !picked.isEmpty {
                HStack {
                    Menu {
                        ForEach(store.memory.albums.filter { $0.id != album }) { target in
                            Button(target.name) {
                                for id in picked { store.move(id, from: album, to: target.id) }
                                picked = []
                            }
                        }
                    } label: { RoundIcon(name: "folder") }
                        .accessibilityLabel("Перенести \(picked.count)")
                    Spacer()
                    if let sort {
                        Button(action: sort) {
                            Text("Разобрать \(picked.count)").fontWeight(.semibold).foregroundStyle(.white)
                                .padding(.horizontal, 24).frame(height: 52).contentShape(Capsule()).floating(accent: true)
                        }
                    } else {
                        Text("Выбрано \(picked.count)").font(.subheadline).padding(.horizontal, 20).frame(height: 52).floating()
                    }
                    Spacer()
                    Button(role: .destructive, action: delete) { RoundIcon(name: "trash", color: .red) }
                        .accessibilityLabel("Удалить \(picked.count)")
                }
                .buttonStyle(.plain)
            }
        }
        .disabled(busy)
        .padding(.horizontal, 20).padding(.bottom, 8)
    }

    /// iPhone сам переспросит. Удалённое 30 дней лежит в «Недавно удалённых».
    private func delete() {
        busy = true
        error = nil
        Task {
            do {
                try await Library.delete(Array(picked))
                for id in picked { store.memory.labels[id] = nil }
                picked = []
                store.reload()
            } catch {
                if (error as? PHPhotosError)?.code != .userCancelled { self.error = error.localizedDescription }
            }
            busy = false
        }
    }
}

/// Вся плёнка по месяцам: выбрать, что разобрать, перенести или удалить.
struct PickScreen: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var sorter: Sorter
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    @State private var parts: [Batch] = []
    @State private var onlyNew = true

    var body: some View {
        PhotoGrid(parts: parts, picked: $picked)
            .navigationTitle(picked.isEmpty ? "Выбор фото" : "Выбрано \(picked.count)")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                Picker("Показать", selection: $onlyNew) {
                    Text("Не разобранные").tag(true)
                    Text("Все").tag(false)
                }
                .pickerStyle(.segmented).padding(.horizontal, 16).padding(.vertical, 8).background(.bar)
            }
            .toolbar(picked.isEmpty ? .visible : .hidden, for: .tabBar)
            .safeAreaInset(edge: .bottom) {
                PickBar(picked: $picked) {
                    sorter.start(store, only: store.photos.filter(picked.contains))
                    dismiss()
                }
            }
            .onAppear(perform: refill)
            .onChange(of: onlyNew) { _ in picked = []; refill() }
            .onChange(of: store.photos) { _ in refill() }
            .onChange(of: picked.isEmpty) { if $0 { refill() } }
    }

    private func refill() { parts = store.months(onlyNew ? store.unsorted : store.photos) }
}
