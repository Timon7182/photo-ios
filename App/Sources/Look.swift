import Photos
import SwiftUI

extension Color {
    static let ink = Color(red: 0.09, green: 0.12, blue: 0.13)
    static let quiet = Color(red: 0.38, green: 0.43, blue: 0.45)
    static let soft = Color(red: 0.945, green: 0.955, blue: 0.96)
    static let leaf = Color(red: 0.12, green: 0.48, blue: 0.36)
    static let leafSoft = Color(red: 0.88, green: 0.95, blue: 0.92)
    static let coral = Color(red: 0.84, green: 0.27, blue: 0.2)
}

extension Font {
    static func round(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: .rounded) }
}

struct Pill: ButtonStyle {
    var fill = Color.leaf
    var text = Color.white
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.round(17))
            .foregroundStyle(text)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(fill, in: Capsule())
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Фото из медиатеки по номеру.
struct Photo: View {
    let id: String
    var side: CGFloat = 300
    var fill = true
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.soft
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            }
        }
        .task(id: id) {
            image = nil
            guard let asset = Library.asset(id) else { return }
            let loaded = await Library.image(asset, side: side, fill: fill)
            if !Task.isCancelled { image = loaded }
        }
    }
}

struct Tile: View {
    let id: String
    var body: some View {
        Color.soft.aspectRatio(1, contentMode: .fit)
            .overlay { Photo(id: id).allowsHitTesting(false) }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
    }
}

func photosWord(_ n: Int) -> String {
    "\(n.formatted(.number.locale(Locale(identifier: "ru_RU")))) фото"
}
