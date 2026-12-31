import Photos
import SwiftUI

struct SwipeScreen: View {
    private enum Act { case drop, keep, file(String?) }

    @EnvironmentObject private var store: Store
    /// nil — вся плёнка, иначе альбом.
    @State private var source: String?
    @State private var queue: [String] = []
    @State private var history: [(String, Act)] = []
    @State private var drag = CGSize.zero
    @State private var flying = false
    @State private var choosing = false
    @State private var reviewing = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if queue.isEmpty { empty } else { cards }
                controls
            }
            .padding(.horizontal, 16).padding(.bottom, 16)
            .navigationTitle(store.memory.albums.first { $0.id == source }?.name ?? "Вся плёнка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarTitleMenu {
                Button("Вся плёнка") { source = nil }
                ForEach(store.memory.albums) { album in Button(album.name) { source = album.id } }
            }
            .toolbar {
                if !store.memory.trash.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Удалить \(store.memory.trash.count)") { reviewing = true }.tint(.red).accessibilityIdentifier("review")
                    }
                }
            }
        }
        .onAppear(perform: refill)
        .onChange(of: source) { _ in history = []; refill() }
        .onChange(of: store.photos) { _ in refill() }
        .fullScreenCover(isPresented: $reviewing) { TrashScreen(restored: refill) }
        .sheet(isPresented: $choosing, onDismiss: { if !flying { withAnimation(.spring()) { drag = .zero } } }) {
            NavigationStack {
                List(store.memory.albums) { album in
                    Button(album.name) { choosing = false; leave(.file(album.id)) }.foregroundStyle(.primary)
                }
                .navigationTitle("В альбом").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { choosing = false } } }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Text("Всё просмотрено").font(.title2.bold())
            Text("Другой альбом можно выбрать сверху").font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var cards: some View {
        GeometryReader { space in
            ZStack {
                // Снизу вверх: следующая карточка уже загружена, пока смотришь текущую.
                ForEach(Array(queue.prefix(2).enumerated()).reversed(), id: \.element) { index, id in
                    Photo(id: id, side: 1400, fill: false)
                        .frame(width: space.size.width, height: space.size.height)
                        .overlay(alignment: .top) { if index == 0 { stamp } }
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .scaleEffect(1 - CGFloat(index) * 0.04)
                        .opacity(index == 0 || drag != .zero ? 1 : 0)
                        .offset(index == 0 ? drag : .zero)
                        .rotationEffect(.degrees(index == 0 ? drag.width / 22 : 0))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged { if !flying { drag = $0.translation } }
                    .onEnded { end in
                        guard !flying else { return }
                        let move = end.translation
                        if move.height < -120, abs(move.height) > abs(move.width) { choosing = true }
                        else if move.width < -100 { leave(.drop) }
                        else if move.width > 100 { leave(.keep) }
                        else { withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { drag = .zero } }
                    }
            )
            .accessibilityElement().accessibilityIdentifier("card")
        }
    }

    @ViewBuilder private var stamp: some View {
        let up = drag.height < -60 && abs(drag.height) > abs(drag.width)
        if up || abs(drag.width) > 40 {
            Text(up ? "В альбом" : drag.width < 0 ? "Удалить" : "Оставить")
                .font(.headline).foregroundStyle(.white)
                .padding(.horizontal, 18).frame(height: 40)
                .background(up ? Color.accentColor : drag.width < 0 ? .red : .green, in: Capsule())
                .padding(.top, 20)
        }
    }

    private var controls: some View {
        HStack {
            control("arrow.uturn.backward", "Вернуть", off: history.isEmpty, undo)
            Spacer()
            control("trash", "Удалить", .red, off: queue.isEmpty) { leave(.drop) }
            Spacer()
            control("folder", "В альбом", off: queue.isEmpty) { choosing = true }
            Spacer()
            control("checkmark", "Оставить", off: queue.isEmpty) { leave(.keep) }
        }
        .padding(.horizontal, 12)
    }

    private func control(_ icon: String, _ name: String, _ color: Color = .primary, off: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { RoundIcon(name: icon, color: color, side: 56) }
            .buttonStyle(.plain).disabled(off || flying).opacity(off ? 0.35 : 1).accessibilityLabel(name)
    }

    private func refill() {
        let trash = Set(store.memory.trash)
        let inside = source.map { album in Set(store.shelves().filter { $0.album == album }.flatMap(\.photos)) }
        queue = store.photos.filter {
            !trash.contains($0) && !store.memory.kept.contains($0) && inside?.contains($0) != false
        }
        drag = .zero
    }

    private func leave(_ act: Act) {
        guard !flying, let id = queue.first else { return }
        flying = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeOut(duration: 0.2)) {
            switch act {
            case .drop: drag = CGSize(width: -700, height: drag.height)
            case .keep: drag = CGSize(width: 700, height: drag.height)
            case .file: drag = CGSize(width: drag.width, height: -1000)
            }
        }
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            switch act {
            case .drop:
                store.memory.trash.append(id)
                history.append((id, act))
            case .keep:
                store.memory.kept.insert(id)
                history.append((id, act))
            case .file(let album):
                history.append((id, .file(store.memory.labels[id])))
                if let album { store.move(id, from: nil, to: album) }
                store.memory.kept.insert(id)
            }
            queue.removeFirst()
            drag = .zero
            flying = false
        }
    }

    private func undo() {
        guard let (id, act) = history.popLast() else { return }
        switch act {
        case .drop: store.memory.trash.removeAll { $0 == id }
        case .keep: store.memory.kept.remove(id)
        case .file(let before):
            store.memory.labels[id] = before
            store.memory.fixed.remove(id)
            store.memory.kept.remove(id)
        }
        queue.removeAll { $0 == id }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { queue.insert(id, at: 0) }
    }
}

struct TrashScreen: View {
    let restored: () -> Void
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var spare: Set<String> = []
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        let doomed = store.memory.trash.filter { !spare.contains($0) }
        NavigationStack {
            ScrollView {
                Text("Сними отметку с того, что хочешь оставить").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 8)
                LazyVGrid(columns: Tile.columns, spacing: 2) {
                    ForEach(store.memory.trash, id: \.self) { id in
                        Button { if spare.remove(id) == nil { spare.insert(id) } } label: {
                            Tile(id: id, picked: !spare.contains(id), color: .red)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("На удаление").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Назад") { close() } } }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                    ActionButton("Удалить \(photosWord(doomed.count))", .danger) {
                        busy = true
                        Task {
                            do {
                                try await Library.delete(doomed)
                                store.memory.trash.removeAll { !spare.contains($0) }
                                for id in doomed { store.memory.labels[id] = nil }
                                close()
                                store.reload()
                            } catch {
                                // Нажал «Не удалять» в окне iPhone: это не ошибка.
                                if (error as? PHPhotosError)?.code != .userCancelled { self.error = error.localizedDescription }
                            }
                            busy = false
                        }
                    }
                    .disabled(busy || doomed.isEmpty).accessibilityIdentifier("delete")
                    Text("30 дней хранятся в «Недавно удалённых»").font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: .infinity).background(.bar)
            }
        }
    }

    private func close() {
        store.memory.trash.removeAll(where: spare.contains)
        store.memory.kept.formUnion(spare)
        restored()
        dismiss()
    }
}
