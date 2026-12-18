import SwiftUI

extension View {
    /// Voegt rechtsboven de accountknop toe (profielfoto of initialen in een standaard glazen toolbarknop)
    /// die Instellingen opent. Gebruik op de rootview binnen de `NavigationStack` van elke tab, vóór je
    /// eigen `.toolbar`, zodat de avatar helemaal rechts staat.
    func accountToolbar() -> some View {
        modifier(AccountToolbarModifier())
    }
}

private struct AccountToolbarModifier: ViewModifier {
    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        content
            // Wat extra ruimte boven de zwevende tabbalk, zodat de laatste sectie/voetnoot er bij het
            // eind van de lijst los van staat (alleen de rootview van de tab, niet de doorgeschoven schermen).
            .safeAreaPadding(.bottom, 12)
            .toolbar {
                // Eigen glasbubbel naast de knoppen van de tab, even groot als een gewone toolbarknop.
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        router.openSettings()
                    } label: {
                        MyAvatar(size: 30)
                    }
                    .accessibilityLabel("Instellingen")
                    .accessibilityIdentifier("account-button")
                }
            }
    }
}

/// Avatar van de ingelogde gebruiker (profielfoto, anders initialen in de gedeelde kleur).
struct MyAvatar: View {
    var size: CGFloat = 40
    @Environment(AuthManager.self) private var auth

    var body: some View {
        PersonAvatar(name: auth.user?.displayName ?? "", username: auth.user?.username ?? "",
                     avatarURL: ProfileStore.shared.avatarURL, size: size)
    }
}
