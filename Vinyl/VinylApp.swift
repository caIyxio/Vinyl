import SwiftUI
import UIKit

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var playerAllowsLandscape = false

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        Self.playerAllowsLandscape ? [.portrait, .landscapeLeft, .landscapeRight] : .portrait
    }

    static func setPlayerLandscapeEnabled(_ enabled: Bool) {
        playerAllowsLandscape = enabled
        let mask: UIInterfaceOrientationMask = enabled
            ? [.portrait, .landscapeLeft, .landscapeRight]
            : .portrait

        if #available(iOS 16.0, *) {
            for scene in UIApplication.shared.connectedScenes {
                guard let windowScene = scene as? UIWindowScene else { continue }
                windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
                windowScene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        } else {
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }
}

@main
struct VinylApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            WelcomeView()
                .environment(\.font, .custom("PlusJakartaSans-Regular", size: 17))
                .preferredColorScheme(.dark)
        }
    }
}
