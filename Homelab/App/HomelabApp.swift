import SwiftUI

@main
struct HomelabApp: App {
    @State private var auth = AuthManager.shared
    @State private var api = APIClient.shared
    @State private var router = AppRouter.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(auth)
                .environment(api)
                .environment(router)
                .onOpenURL { router.handleOpenURL($0) }
                .preferredColorScheme(DemoMode.colorScheme)
                .onAppear {
                    if let tab = DemoMode.startTab { router.selectedTab = tab }
                    if DemoMode.simulatesShare, let url = DemoMode.sharedFileURL() { router.handleOpenURL(url) }
                }
        }
    }
}
