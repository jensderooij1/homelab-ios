import SwiftUI

extension View {
    /// Voegt rechtsboven de accountknop (avatar met initialen) toe die het accountvenster opent.
    /// Gebruik op de rootview binnen de `NavigationStack` van elke tab, ná je eigen `.toolbar`,
    /// zodat de avatar helemaal rechts staat, los van de andere knoppen.
    func accountToolbar() -> some View {
        modifier(AccountToolbarModifier())
    }
}

private struct AccountToolbarModifier: ViewModifier {
    @Environment(AuthManager.self) private var auth
    @State private var showAccount = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                // Eigen glasbubbel, niet samengevoegd met de knoppen van de tab
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAccount = true
                    } label: {
                        AvatarView(initials: auth.user?.initials ?? "", size: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Account")
                    .accessibilityIdentifier("account-button")
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .sheet(isPresented: $showAccount) {
                AccountSheet()
            }
    }
}
