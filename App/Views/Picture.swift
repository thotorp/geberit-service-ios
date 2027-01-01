import SwiftUI

/// A drawing of the maintenance. Drawn in dark lines, so on white in the dark look as well.
struct Picture: View {
    let name: String
    var isSmall = false

    init(_ name: String, isSmall: Bool = false) {
        self.name = name
        self.isSmall = isSmall
    }

    var body: some View {
        Image(name).resizable().scaledToFit()
            // All the drawings are 960 by 600. A switch asks its label for its full size, so the height of a
            // small one has to be said as well.
            .frame(width: isSmall ? 92 : nil, height: isSmall ? 57.5 : nil)
            .frame(maxWidth: isSmall ? nil : 340)
            .padding(isSmall ? 3 : 8)
            .frame(maxWidth: isSmall ? nil : .infinity)
            .background(.white, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

/// A line of the maintenance page: the drawing, the name, and how things stand under it.
struct PictureRow<Detail: View>: View {
    let picture: String
    let title: String
    let detail: Detail

    init(_ picture: String, _ title: String, @ViewBuilder detail: () -> Detail) {
        self.picture = picture
        self.title = title
        self.detail = detail()
    }

    var body: some View {
        HStack(spacing: 12) {
            Picture(picture, isSmall: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                detail.font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

extension PictureRow where Detail == EmptyView {
    init(_ picture: String, _ title: String) { self.init(picture, title) { EmptyView() } }
}
