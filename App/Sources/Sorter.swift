import Photos
import UIKit
import Vision

enum Server {
    static let base = URL(string: "https://foto.188-40-230-144.sslip.io")!

    /// Проверяет код и отдаёт личные названия альбомов: в открытом коде их нет.
    static func check(_ code: String) async throws -> [String: String] {
        struct Answer: Decodable { let names: [String: String]? }
        return try JSONDecoder().decode(Answer.self, from: try await send("check", code: code, body: nil)).names ?? [:]
    }

    static func sort(sheet: Data, count: Int, albums: [Album], code: String) async throws -> [Int] {
        let body: [String: Any] = [
            "image": sheet.base64EncodedString(), "count": count,
            "albums": albums.map { ["name": $0.name, "hint": $0.hint] },
        ]
        let data = try await send("sort", code: code, body: JSONSerialization.data(withJSONObject: body))
        struct Answer: Decodable { let labels: [Int] }
        let labels = try JSONDecoder().decode(Answer.self, from: data).labels
        guard labels.count == count else { throw Trouble.server("Сервер ответил не на все фото") }
        return labels
    }

    private static func send(_ path: String, code: String, body: Data?) async throws -> Data {
        var request = URLRequest(url: base.appending(path: path), timeoutInterval: 200)
        // Заголовок принимает только латиницу; остальное всё равно не код.
        request.setValue(code.filter(\.isASCII), forHTTPHeaderField: "X-Code")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await URLSession.shared.data(for: request) } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw Trouble.offline
        }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 401: throw Trouble.code
        default:
            let text = (try? JSONSerialization.jsonObject(with: data) as? [String: String])?["error"]
            throw Trouble.server(text ?? "Сервер сейчас недоступен")
        }
    }
}

@MainActor
final class Sorter: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var done = 0
    @Published private(set) var total = 0
    @Published private(set) var started = Date()
    @Published var error: String?

    static let perSheet = 20
    private var task: Task<Void, Never>?
    private var flying: [Task<[String: String], Error>] = []

    func start(_ store: Store, limit: Int? = nil, only: [String]? = nil) {
        guard !running else { return }
        let queue = only ?? limit.map { Array(store.unsorted.prefix($0)) } ?? store.unsorted
        guard !queue.isEmpty else { return }
        (running, done, total, started, error) = (true, 0, queue.count, Date(), nil)
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task {
            do { try await run(queue, store) } catch { if !(error is CancellationError) { self.error = error.localizedDescription } }
            store.saveNow()
            running = false
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    func stop() {
        task?.cancel()
        cancelFlying()
    }

    private func cancelFlying() {
        flying.forEach { $0.cancel() }
        flying = []
    }

    private func finish(_ part: [String: String], _ store: Store) {
        store.memory.labels.merge(part) { $1 }
        done += part.count
    }

    private func run(_ queue: [String], _ store: Store) async throws {
        let code = store.memory.code
        // Скриншоты телефон узнаёт сам, Claude про них не спрашиваем.
        let albums = store.memory.albums.filter { $0.id != Album.shots }
        let has = Set(store.memory.albums.map(\.id))

        var sheet: [(String, UIImage)] = []
        defer { cancelFlying() }

        for start in stride(from: 0, to: queue.count, by: 10) {
            try Task.checkCancellation()
            let looks = await Self.look(Array(queue[start..<min(start + 10, queue.count)]))
            var local: [String: String] = [:]
            for (id, look) in looks {
                switch look {
                case .screenshot: local[id] = has.contains(Album.shots) ? Album.shots : ""
                case .document: local[id] = has.contains(Album.docs) ? Album.docs : ""
                // Не загрузилось из iCloud: останется неразобранным и попадёт в следующий запуск.
                case .missing: total -= 1
                case .photo(let image): sheet.append((id, image))
                }
            }
            finish(local, store)
            if sheet.count >= Self.perSheet {
                let batch = Array(sheet.prefix(Self.perSheet))
                sheet.removeFirst(Self.perSheet)
                // Одновременно в пути не больше трёх листов.
                if flying.count == 3 { finish(try await flying.removeFirst().value, store) }
                flying.append(Task.detached { try await Self.ask(batch, albums, code) })
            }
        }
        if !sheet.isEmpty {
            let batch = sheet
            flying.append(Task.detached { try await Self.ask(batch, albums, code) })
        }
        while !flying.isEmpty { finish(try await flying.removeFirst().value, store) }
        if done == 0 { throw Trouble.server("Фото не загрузились из iCloud. Проверь интернет и попробуй ещё раз.") }
    }

    private enum Look { case screenshot, document, missing, photo(UIImage) }

    private nonisolated static func look(_ ids: [String]) async -> [(String, Look)] {
        await withTaskGroup(of: (Int, String, Look).self) { group in
            for (index, id) in ids.enumerated() {
                group.addTask {
                    guard let asset = Library.asset(id) else { return (index, id, .missing) }
                    if asset.mediaSubtypes.contains(.photoScreenshot) { return (index, id, .screenshot) }
                    guard let image = await Library.image(asset, side: 400) else { return (index, id, .missing) }
                    return (index, id, await isDocument(image) ? .document : .photo(image))
                }
            }
            var all: [(Int, String, Look)] = []
            for await one in group { all.append(one) }
            return all.sorted { $0.0 < $1.0 }.map { ($0.1, $0.2) }
        }
    }

    /// Документы, чеки и карты отсеиваем прямо на телефоне, на сервер они не уходят.
    private nonisolated static func isDocument(_ image: UIImage) async -> Bool {
        // Vision работает долго и без пауз: держим его на своей очереди, чтобы не занимать общие потоки.
        await withCheckedContinuation { done in eyes.async { done.resume(returning: classify(image)) } }
    }

    private nonisolated static let eyes = DispatchQueue(label: "vision", qos: .userInitiated)

    private nonisolated static func classify(_ image: UIImage) -> Bool {
        guard let picture = image.cgImage else { return false }
        let request = VNClassifyImageRequest()
        #if targetEnvironment(simulator)
        request.usesCPUOnly = true
        #endif
        try? VNImageRequestHandler(cgImage: picture).perform([request])
        let words = ["document", "receipt", "credit_card", "passport", "printed_page", "handwriting"]
        return (request.results ?? []).contains { $0.confidence > 0.5 && words.contains($0.identifier) }
    }

    private nonisolated static func ask(_ batch: [(String, UIImage)], _ albums: [Album], _ code: String) async throws -> [String: String] {
        let sheet = draw(batch.map(\.1))
        var attempt = 0
        while true {
            do {
                let numbers = try await Server.sort(sheet: sheet, count: batch.count, albums: albums, code: code)
                return Dictionary(uniqueKeysWithValues: zip(batch, numbers).map { item, number in
                    (item.0, number > 0 && number <= albums.count ? albums[number - 1].id : "")
                })
            } catch Trouble.code { throw Trouble.code } catch {
                attempt += 1
                try Task.checkCancellation()
                if attempt == 4 { throw error }
                try await Task.sleep(for: .seconds(attempt * 5))
            }
        }
    }

    /// Лист 5 в ряд, у каждой копии номер в углу.
    private nonisolated static func draw(_ images: [UIImage]) -> Data {
        let cell: CGFloat = 300, columns = 5
        let rows = (images.count + columns - 1) / columns
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: cell * CGFloat(columns), height: cell * CGFloat(rows))
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.72) { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (index, image) in images.enumerated() {
                let box = CGRect(x: CGFloat(index % columns) * cell, y: CGFloat(index / columns) * cell, width: cell, height: cell)
                    .insetBy(dx: 4, dy: 4)
                let k = min(box.width / image.size.width, box.height / image.size.height)
                let fit = CGSize(width: image.size.width * k, height: image.size.height * k)
                image.draw(in: CGRect(x: box.midX - fit.width / 2, y: box.midY - fit.height / 2, width: fit.width, height: fit.height))
                let tag = CGRect(x: box.minX, y: box.minY, width: 52, height: 38)
                UIColor.black.setFill()
                context.fill(tag)
                let style = NSMutableParagraphStyle()
                style.alignment = .center
                ("\(index + 1)" as NSString).draw(in: tag.offsetBy(dx: 0, dy: 2), withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 28), .foregroundColor: UIColor.white, .paragraphStyle: style,
                ])
            }
        }
    }
}
