import SwiftUI

/// The iPhone and iPad app (experimental port, ZF-99). It shares the engine, the bridge and the
/// archive models with the Mac app; only the interface and file access are its own.
@main
struct ZforgeMobileApp: App {
    @State private var model = MobileAppModel()

    var body: some Scene {
        WindowGroup {
            MobileRootView()
                .environment(model)
                .onOpenURL { url in
                    Task { await model.openExternal(url) }
                }
        }
    }
}
