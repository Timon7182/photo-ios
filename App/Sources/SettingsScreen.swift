import SwiftUI

struct SettingsScreen: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var sorter: Sorter
    @State private var editing: Album?
    @State private var ask: Ask?
    @State private var error: String?

    private enum Ask: String, Identifiable {
        case again = "Разобрать всё заново?", albums = "Убрать альбомы приложения?", kept = "Показать просмотренные снова?"
        var id: String { rawValue }
        var text: String {
            switch self {
            case .again: "Прошлый разбор и ручные переносы сбросятся. Фото не удалятся."
            case .albums: "Из «Фото» исчезнет папка «Фоторазбор». Сами фото останутся."
            case .kept: "Фото, которые ты оставил, снова появятся в «Уборке»."
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.memory.albums) { album in
                        Button { editing = album } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(album.name).font(.round(17)).foregroundStyle(Color.ink)
                                if !album.hint.isEmpty { Text(album.hint).font(.system(size: 14)).foregroundStyle(Color.quiet) }
                            }
                        }
                    }
                    Button("Добавить альбом") { editing = Album(name: "") }.font(.round(17))
                } header: { Text("Альбомы") } footer: {
                    Text("После правок нажми «Разложить» на первой вкладке. Новый альбом действует на ещё не разобранные фото. Чтобы применить ко всем, разбери заново.")
                }
                Section {
                    Button("Разобрать всё заново") { ask = .again }
                    Button("Показать просмотренные снова") { ask = .kept }
                    Button("Убрать альбомы приложения") { ask = .albums }
                    Button("Сменить код") { store.memory.code = "" }
                }
                if let error { Text(error).foregroundStyle(Color.coral) }
            }
            .disabled(sorter.running)
            .navigationTitle("Настройки")
            .fullScreenCover(item: $editing) { AlbumEditor(album: $0) }
            .alert(ask?.rawValue ?? "", isPresented: Binding { ask != nil } set: { if !$0 { ask = nil } }, presenting: ask) { what in
                Button("Да") { act(what) }
                Button("Отмена", role: .cancel) {}
            } message: { Text($0.text) }
        }
    }

    private func act(_ what: Ask) {
        switch what {
        case .again: store.memory.labels = [:]; store.memory.fixed = []; store.memory.out = []
        case .kept: store.memory.kept = []; store.reload()
        case .albums:
            Task { do { try await Library.removeAlbums(store); error = nil } catch { self.error = error.localizedDescription } }
        }
    }
}

struct AlbumEditor: View {
    @State var album: Album
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let old = store.memory.albums.firstIndex { $0.id == album.id }
        NavigationStack {
            Form {
                Section { TextField("Название", text: $album.name) }
                Section { TextField("Что сюда класть", text: $album.hint, axis: .vertical).lineLimit(2...5) } footer: {
                    Text("Эту подсказку читает Claude. Людей по лицу он не узнаёт.")
                }
                Section {
                    Picker("Делить", selection: $album.split) { ForEach(Split.allCases) { Text($0.name).tag($0) } }
                } footer: {
                    switch album.split {
                    case .none: EmptyView()
                    case .months: Text("Если в «Фото» есть твой альбом с таким же названием, приложение возьмёт фото из него, а не догадки Claude.")
                    case .trips: Text("Сюда попадёт всё, что снято за пределами Казахстана, и то, что Claude назвал путешествием.")
                    }
                }
                if let old {
                    Button("Удалить альбом", role: .destructive) {
                        store.memory.albums.remove(at: old)
                        dismiss()
                    }
                }
            }
            .navigationTitle(old == nil ? "Новый альбом" : "Альбом").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        album.name = album.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let old { store.memory.albums[old] = album } else { store.memory.albums.append(album) }
                        store.reload()
                        dismiss()
                    }
                    .disabled(album.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
