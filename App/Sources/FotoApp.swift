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
                .tint(.leaf)
                .foregroundStyle(Color.ink)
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
                SortScreen().tabItem { Label("Альбомы", systemImage: "square.stack") }
                SwipeScreen().tabItem { Label("Уборка", systemImage: "hand.draw") }
                SettingsScreen().tabItem { Label("Настройки", systemImage: "slider.horizontal.3") }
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
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text("Фоторазбор").font(.round(38, .bold))
            Text("Введи код, который прислал бот. Он нужен один раз.").font(.system(size: 17)).foregroundStyle(Color.quiet)
            TextField("Код", text: $code)
                .font(.round(24)).textInputAutocapitalization(.characters).autocorrectionDisabled()
                .padding(.horizontal, 22).frame(height: 62)
                .background(Color.soft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .accessibilityIdentifier("code")
            if let error { Text(error).font(.system(size: 15)).foregroundStyle(Color.coral) }
            Button(busy ? "Проверяю…" : "Войти") {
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
            .buttonStyle(Pill()).disabled(busy || code.isEmpty)
            Spacer()
            Spacer()
        }
        .padding(24)
    }
}

struct AccessScreen: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text("Нужен доступ ко всем фото").font(.round(32, .bold))
            Text("Оригиналы остаются на телефоне. Для разбора уходят только маленькие копии, на сервере они не хранятся. Их видит Claude. Скриншоты не отправляются, документы телефон старается отсеять сам.")
                .font(.system(size: 17)).foregroundStyle(Color.quiet)
            Text("Личное заранее убери в альбом «Скрытые»: его приложение не видит.")
                .font(.system(size: 17)).foregroundStyle(Color.quiet)
            if store.access == .notDetermined {
                Button("Дать доступ") { Task { await store.askAccess() } }.buttonStyle(Pill())
            } else {
                Text("Сейчас доступ закрыт или открыт не ко всем фото. В настройках выбери «Фото» → «Полный доступ».").font(.system(size: 15))
                Button("Открыть настройки") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(Pill())
            }
            Spacer()
        }
        .padding(24)
    }
}
