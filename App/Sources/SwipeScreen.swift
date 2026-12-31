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
        VStack(spacing: 14) {
            HStack {
                Menu {
                    Button("Вся плёнка") { source = nil }
                    ForEach(store.memory.albums) { album in Button(album.name) { source = album.id } }
                } label: {
                    HStack(spacing: 6) {
                        Text(store.memory.albums.first { $0.id == source }?.name ?? "Вся плёнка").lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold))
                    }
                    .font(.round(17)).foregroundStyle(Color.ink)
                    .padding(.horizontal, 18).frame(height: 46).background(Color.soft, in: Capsule())
                }
                Spacer()
                if !store.memory.trash.isEmpty {
                    Button { reviewing = true } label: {
                        Text("Удалить \(store.memory.trash.count)").font(.round(17)).foregroundStyle(.white)
                            .padding(.horizontal, 18).frame(height: 46).background(Color.coral, in: Capsule())
                    }
                    .accessibilityIdentifier("review")
                }
            }
            if queue.isEmpty { empty } else { cards }
            controls
        }
        .padding(18)
        .onAppear(perform: refill)
        .onChange(of: source) { _ in history = []; refill() }
        .onChange(of: store.photos) { _ in refill() }
        .fullScreenCover(isPresented: $reviewing) { TrashScreen(restored: refill) }
        .confirmationDialog("В какой альбом?", isPresented: $choosing, titleVisibility: .visible) {
            ForEach(store.memory.albums) { album in Button(album.name) { leave(.file(album.id)) } }
            Button("Отмена", role: .cancel) { withAnimation(.spring()) { drag = .zero } }
        }
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Text("Здесь всё просмотрено").font(.round(26, .bold))
            Text("Выбери другой альбом сверху или удали отмеченные.").font(.system(size: 16)).foregroundStyle(Color.quiet)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var cards: some View {
        GeometryReader { space in
            ZStack {
                // Снизу вверх: следующая карточка уже загружена, пока смотришь текущую.
                ForEach(Array(queue.prefix(3).enumerated()).reversed(), id: \.element) { index, id in
                    Photo(id: id, side: 1400, fill: false)
                        .frame(width: space.size.width, height: space.size.height)
                        .overlay(alignment: .top) { if index == 0 { stamp } }
                        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Color.ink.opacity(0.07)))
                        .scaleEffect(1 - CGFloat(index) * 0.04)
                        .offset(y: CGFloat(index) * 12)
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
        .padding(.bottom, 24)
    }

    @ViewBuilder private var stamp: some View {
        let up = drag.height < -60 && abs(drag.height) > abs(drag.width)
        if up || abs(drag.width) > 40 {
            Text(up ? "В альбом" : drag.width < 0 ? "Удалить" : "Оставить")
                .font(.round(22, .bold)).foregroundStyle(.white)
                .padding(.horizontal, 22).frame(height: 50)
                .background(up ? Color.ink : drag.width < 0 ? .coral : .leaf, in: Capsule())
                .padding(.top, 26)
        }
    }

    private var controls: some View {
        HStack(spacing: 16) {
            round("arrow.uturn.backward", "Вернуть", .quiet, 52, off: history.isEmpty, undo)
            round("trash", "Удалить", .coral, 68, off: queue.isEmpty) { leave(.drop) }
            round("rectangle.stack.badge.plus", "В альбом", .ink, 52, off: queue.isEmpty) { choosing = true }
            round("checkmark", "Оставить", .leaf, 68, off: queue.isEmpty) { leave(.keep) }
        }
    }

    private func round(_ icon: String, _ name: String, _ color: Color, _ size: CGFloat, off: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: size * 0.36, weight: .bold)).foregroundStyle(color)
                .frame(width: size, height: size).background(Color.soft, in: Circle())
        }
        .disabled(off || flying).opacity(off ? 0.4 : 1).accessibilityLabel(name)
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
                Text("Нажми на фото, которое хочешь спасти.").font(.system(size: 15)).foregroundStyle(Color.quiet).padding(.top, 8)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(store.memory.trash, id: \.self) { id in
                        Button { if spare.remove(id) == nil { spare.insert(id) } } label: {
                            Tile(id: id).opacity(spare.contains(id) ? 0.35 : 1).modifier(Mark(on: !spare.contains(id), color: .coral))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
            }
            .navigationTitle("На удаление").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Назад") { close() } } }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let error { Text(error).font(.system(size: 14)).foregroundStyle(Color.coral) }
                    Button("Удалить \(photosWord(doomed.count))") {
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
                    .buttonStyle(Pill(fill: .coral)).disabled(busy || doomed.isEmpty).accessibilityIdentifier("delete")
                    Text("Ещё 30 дней их можно вернуть из «Недавно удалённых»").font(.system(size: 13)).foregroundStyle(Color.quiet)
                }
                .padding(.horizontal, 18).padding(.vertical, 10).background(.white)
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
