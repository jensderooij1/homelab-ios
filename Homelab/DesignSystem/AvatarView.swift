import SwiftUI

/// Rond avatar met initialen (zoals Contacten/Instellingen). Kleur: vaste blauwe gradiënt,
/// of geef `tint` mee voor een eigen kleur per persoon.
///
///     AvatarView(initials: "JR", size: 60)
struct AvatarView: View {
    let initials: String
    var size: CGFloat = 40
    var tint: Color = Color(red: 0.16, green: 0.47, blue: 0.96)

    var body: some View {
        Circle()
            .fill(tint.gradient)
            .overlay {
                Text(initials.isEmpty ? "?" : initials)
                    .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.5)
                    .padding(size * 0.12)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

#Preview {
    HStack { AvatarView(initials: "J", size: 32); AvatarView(initials: "JR", size: 60) }
}
