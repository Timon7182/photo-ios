import SwiftUI

@main
struct FotoApp: App {
    @StateObject private var store = Store()
    @StateObject private var sorter = Sorter()
    @StateObject private var places = Places()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Root()
                .environmentObject(store)
                .environmentObject(sorter)
                .environmentObject(places)
                .environment(\.locale, Locale(identifier: "ru_RU"))
                .onChange(of: phase) { now in
                    if now == .active, !sorter.running { store.reload() }
                    if now == .background { store.saveNow() }
                }
        }
    }
}

struct Root: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        if store.memory.code.isEmpty {
            CodeScreen()
        } else if store.access != .authorized {
            AccessScreen()
        } else {
            TabView {
                SortScreen().tabItem { Label("Альбомы", systemImage: "rectangle.stack") }
                SwipeScreen().tabItem { Label("Уборка", systemImage: "hand.draw") }
                SettingsScreen().tabItem { Label("Настройки", systemImage: "gearshape") }
            }
        }
    }
}

struct CodeScreen: View {
    @EnvironmentObject private var store: Store
    @State private var code = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        Intro(icon: "photo.stack", title: "Фоторазбор", text: "Введи код, он нужен один раз") {
            TextField("Код", text: $code)
                .font(.title3).multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                .frame(height: 52).background(Color(.secondarySystemBackground), in: Capsule())
                .accessibilityIdentifier("code")
            if let error { Text(error).font(.subheadline).foregroundStyle(.red) }
            ActionButton(busy ? "Проверяю…" : "Войти") {
                busy = true
                error = nil
                Task {
                    let clean = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    do {
                        let names = try await Server.check(clean)
                        for index in store.memory.albums.indices {
                            if let name = names[store.memory.albums[index].id] { store.memory.albums[index].name = name }
                        }
                        store.memory.code = clean
                    } catch { self.error = error.localizedDescription }
                    busy = false
                }
            }
            .disabled(busy || code.isEmpty)
        }
    }
}

/// Экран до начала работы: символ, заголовок, короткий текст и действие внизу.
struct Intro<Actions: View>: View {
    let icon: String
    let title: String
    let text: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: icon).font(.system(size: 56)).foregroundStyle(Color.accentColor).padding(.bottom, 8)
            Text(title).font(.largeTitle.bold())
            Text(text).foregroundStyle(.secondary)
            Spacer()
            actions
        }
        .multilineTextAlignment(.center).padding(.horizontal, 24).padding(.bottom, 16)
    }
}

struct AccessScreen: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        Intro(icon: "photo.on.rectangle.angled", title: "Доступ к фото", text: """
        Оригиналы остаются на телефоне. Claude получает только маленькие копии, на сервере они не хранятся.

        Скриншоты не отправляются, документы телефон старается отсеять. Личное убери в «Скрытые»: их приложение не видит.
        """) {
            if store.access == .notDetermined {
                ActionButton("Продолжить") { Task { await store.askAccess() } }
            } else {
                Text("Нужен полный доступ: Настройки → Фото").font(.subheadline)
                ActionButton("Открыть настройки") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
        }
    }
}
