import Combine
import Foundation
import UIKit

@MainActor
final class CarbyneBridge: ObservableObject {
    static let shared = CarbyneBridge()

    @Published private(set) var isAvailable = false

    private let launchURL = URL(string: "carbyne://vinyl/continue")!

    private init() {
        refreshAvailability()
    }

    func refreshAvailability() {
        // iOS only reports apps whose URL schemes are explicitly queried in Info.plist.
        isAvailable = UIApplication.shared.canOpenURL(URL(string: "carbyne://")!)
    }

    func continueWithCarbyne() {
        guard isAvailable else { return }
        UIApplication.shared.open(launchURL)
    }
}
