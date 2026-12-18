import SwiftUI
import UIKit

/// Rond avatar met initialen (zoals Contacten/Instellingen). Kleur: vaste blauwe gradiënt,
/// of geef `tint` mee voor een eigen kleur per persoon. Voor mensen: gebruik `PersonAvatar`.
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

/// Avatar van een persoon: profielfoto (`avatarURL`, met cache) of initialen in een kleur die uit de
/// gebruikersnaam volgt (zelfde hash als de webversie). Overal dezelfde identiteit: is dit de ingelogde
/// gebruiker, dan wint de profielfoto uit `ProfileStore` (die is na een wijziging al bijgewerkt).
///
///     PersonAvatar(name: u.name, username: u.username, avatarURL: u.avatarURL, size: 40)
struct PersonAvatar: View {
    let name: String
    let username: String
    var avatarURL: String?
    var size: CGFloat = 40

    @Environment(APIClient.self) private var api
    @Environment(AuthManager.self) private var auth
    @State private var image: UIImage?

    private var path: String? {
        if !username.isEmpty, username == auth.user?.username, ProfileStore.shared.loaded {
            return ProfileStore.shared.avatarURL
        }
        return avatarURL
    }

    var body: some View {
        Group {
            if let path, let img = image ?? AvatarImages.cached(path) {
                Image(uiImage: img)
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                AvatarView(initials: Self.initials(name: name, username: username), size: size,
                           tint: Self.color(username: username))
            }
        }
        .accessibilityHidden(true)
        .task(id: path) {
            image = nil
            guard let path else { return }
            image = await AvatarImages.load(path, api: api)
        }
    }

    /// Maximaal twee initialen ("Sam de Vries" → "SV", "Anne-Marie" → "AM").
    static func initials(name: String, username: String) -> String {
        let parts = (name.isEmpty ? username : name)
            .split(whereSeparator: { $0 == " " || $0 == "-" || $0.isNewline }).map(String.init)
        let first = parts.first?.first.map(String.init) ?? ""
        let last = parts.count > 1 ? (parts.last?.first.map(String.init) ?? "") : ""
        return (first + last).uppercased()
    }

    private static let hexColors: [UInt32] = [0xff9500, 0x34c759, 0x007aff, 0xaf52de, 0xff2d55, 0x5ac8fa, 0xffcc00, 0x5856d6, 0x30b0c7, 0xa2845e]

    /// Vaste kleur per gebruikersnaam.
    static func color(username: String) -> Color {
        var h: UInt32 = 0
        for c in username.utf16 { h = h &* 31 &+ UInt32(c) }
        let hex = hexColors[Int(h % UInt32(hexColors.count))]
        return Color(red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                     blue: Double(hex & 0xff) / 255)
    }
}

#Preview {
    HStack { AvatarView(initials: "J", size: 32); AvatarView(initials: "JR", size: 60) }
}
