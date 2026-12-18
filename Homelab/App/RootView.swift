import SwiftUI

/// Loginscherm of de tabs, afhankelijk van `AuthManager.state`.
struct RootView: View {
    @Environment(AuthManager.self) private var auth

    var body: some View {
        Group {
            switch auth.state {
            case .signedOut: LoginView()
            case .signedIn:
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-HomelabDemoBandLab") {
                    ButtonBandLab()
                } else if ProcessInfo.processInfo.arguments.contains("-HomelabDemoWidgetLab") {
                    WidgetLab()
                } else {
                    MainTabView()
                }
                #else
                MainTabView()
                #endif
            }
        }
        .animation(.smooth, value: auth.state)
    }
}

struct MainTabView: View {
    @Environment(AppRouter.self) private var router
    @Environment(APIClient.self) private var api

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.selectedTab) {
            Tab("Apps", systemImage: "square.grid.2x2", value: AppTab.apps) { AppsView() }
            Tab("Servers", systemImage: "server.rack", value: AppTab.servers) { ServersView() }
            Tab("Actual", systemImage: "eurosign.circle", value: AppTab.actual) { ActualView() }
            Tab("Marktspeur", systemImage: "tag", value: AppTab.marktspeur) { MarktspeurView() }
            Tab("Gebruikers", systemImage: "person.2", value: AppTab.gebruikers) { GebruikersView() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // Eén Instellingen-sheet voor de hele app (avatar rechtsboven op elke tab, of een deep link).
        .sheet(isPresented: $router.settingsPresented) {
            SettingsView(initialRoute: router.settingsRoute)
        }
        .task { await ProfileStore.shared.load(api) }
        .onDisappear { ProfileStore.shared.reset() }
    }
}
