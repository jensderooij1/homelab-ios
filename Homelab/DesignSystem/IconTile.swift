import SwiftUI

/// Afgerond vierkant icoon (wit symbool op een kleur), zoals in Instellingen. Voor de icoonkolom van
/// navigatierijen: `Label { Text("Zoeken") } icon: { IconTile("magnifyingglass", color: .blue) }`.
struct IconTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 30

    init(_ symbol: String, color: Color, size: CGFloat = 30) {
        self.symbol = symbol
        self.color = color
        self.size = size
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: DS.iconTileRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}
