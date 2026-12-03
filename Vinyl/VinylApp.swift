import SwiftUI

@main
struct VinylApp: App {
    var body: some Scene {
        WindowGroup {
            WelcomeView()
                .environment(\.font, .custom("PlusJakartaSans-Regular", size: 17))
                .preferredColorScheme(.dark)
        }
    }
}
