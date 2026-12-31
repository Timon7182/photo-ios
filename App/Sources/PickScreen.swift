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
                        if !part.title.isEmpty { header(part) }
                    }
                }
            }
            .padding(12)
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
            Text("\(part.title), \(part.photos.count)").font(.round(18))
            Spacer()
            Button(full ? "Снять" : "Выбрать") {
                if full { picked.subtract(part.photos) } else { picked.formUnion(part.photos) }
            }
            .font(.round(15)).foregroundStyle(Color.leaf)
        }
        .frame(minHeight: 44)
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
            if let error { Text(error).font(.system(size: 14)).foregroundStyle(Color.coral) }
            if picked.isEmpty {
                Text("Нажми на фото или выбери все сразу").font(.system(size: 14)).foregroundStyle(Color.quiet).padding(.vertical, 6)
            } else {
                if let sort { Button("Разобрать \(picked.count)", action: sort).buttonStyle(Pill()) }
                HStack(spacing: 10) {
                    Menu {
                        ForEach(store.memory.albums.filter { $0.id != album }) { target in
                            Button(target.name) {
                                for id in picked { store.move(id, from: album, to: target.id) }
                                picked = []
                            }
                        }
                    } label: { capsule("Перенести \(picked.count)", .ink) }
                    Button(action: delete) { capsule("Удалить \(picked.count)", .coral) }
                }
            }
        }
        .disabled(busy)
        .padding(.horizontal, 18).padding(.vertical, 10).frame(maxWidth: .infinity).background(.white)
    }

    private func capsule(_ text: String, _ color: Color) -> some View {
        Text(text).font(.round(16)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(.white)
            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 52).background(color, in: Capsule())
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
                .pickerStyle(.segmented).padding(.horizontal, 18).padding(.vertical, 8).background(.white)
            }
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
