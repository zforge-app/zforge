import UIKit

/// The iPhone and iPad app is a document app (ZF-101, archive-centric model of 2026-12-10): the
/// system's document launch scene, branded for Zforge, with the system browser embedded, and
/// Zforge's own screen for an open archive.
@main
final class ZforgeAppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        UISceneConfiguration(name: "Default Configuration", sessionRole: session.role)
    }
}

final class ZforgeSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var documentController: ArchiveDocumentViewController?
    private var model: MobileAppModel?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        let model = MobileAppModel(presenter: MobilePresenter(window: window))
        self.model = model
        MobileSettings.publishVersion()
        let controller = ArchiveDocumentViewController(model: model)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        documentController = controller
        if let url = options.urlContexts.first?.url { controller.openExternal(url) }
        if let fixture = MobileUITestFixture.requested() {
            Task {
                do {
                    controller.openArchive(at: try await fixture.make(with: model.engine))
                } catch {
                    preconditionFailure("The UI test fixture \(fixture.fileName) could not be made: \(error)")
                }
            }
        }
    }

    /// The window closed, or the system let it go in the background: what it was doing ends.
    func sceneDidDisconnect(_ scene: UIScene) {
        model?.windowDidClose()
        model = nil
        documentController = nil
        window = nil
    }

    /// An archive opened from Files or another app ("Open in Zforge").
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let url = URLContexts.first?.url { documentController?.openExternal(url) }
    }
}
