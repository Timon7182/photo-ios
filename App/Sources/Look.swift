import Photos
import SwiftUI

/// Большая кнопка на экране. Цветная на экране только одна, главная.
struct ActionButton: View {
    enum Kind { case main, second, danger }
    let title: String
    var kind = Kind.main
    let action: () -> Void

    init(_ title: String, _ kind: Kind = .main, action: @escaping () -> Void) {
        (self.title, self.kind, self.action) = (title, kind, action)
    }

    var body: some View {
        let button = Button(role: kind == .danger ? .destructive : nil, action: action) {
            Text(title).fontWeight(.semibold).frame(maxWidth: .infinity)
        }
        .controlSize(.large).buttonBorderShape(.capsule)
        switch kind {
        case .main: button.buttonStyle(.borderedProminent)
        case .second: button.buttonStyle(.bordered)
        case .danger: button.buttonStyle(.borderedProminent).tint(.red)
        }
    }
}

extension View {
    /// Плавающая кнопка над фото: стекло iOS 26, на старых системах матовый материал.
    @ViewBuilder func floating(accent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(accent ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: Capsule())
        } else if accent {
            background(Color.accentColor, in: Capsule())
        } else {
            background(.regularMaterial, in: Capsule())
        }
    }
}

/// Круглая плавающая кнопка с символом.
struct RoundIcon: View {
    let name: String
    var color = Color.primary
    var side: CGFloat = 52
    var body: some View {
        Image(systemName: name).font(.system(size: side * 0.36, weight: .medium)).foregroundStyle(color)
            .frame(width: side, height: side).contentShape(Circle()).floating()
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
            Color(.secondarySystemBackground)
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

/// Квадрат в сетке, вплотную к соседям, как в «Фото».
struct Tile: View {
    let id: String
    var picked = false
    var color = Color.accentColor

    static let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        Color(.secondarySystemBackground).aspectRatio(1, contentMode: .fit)
            .overlay { Photo(id: id).allowsHitTesting(false) }
            .clipped()
            .overlay { if picked { Color.white.opacity(0.25) } }
            .overlay(alignment: .bottomTrailing) {
                if picked {
                    Image(systemName: "checkmark.circle.fill").font(.title3)
                        .symbolRenderingMode(.palette).foregroundStyle(.white, color).padding(6)
                }
            }
            .contentShape(Rectangle())
            .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

func photosWord(_ n: Int) -> String {
    "\(n.formatted(.number.locale(Locale(identifier: "ru_RU")))) фото"
}
