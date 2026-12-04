import ActivityKit
import Foundation

@available(iOS 16.1, *)
struct VinylPlaybackAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var isPlaying: Bool
    }

    var songID: String
}

@available(iOS 16.1, *)
@MainActor
enum VinylPlaybackActivity {
    static func start(songID: String, title: String, artist: String) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = VinylPlaybackAttributes(songID: songID)
        let state = VinylPlaybackAttributes.ContentState(title: title, artist: artist, isPlaying: true)
        do {
            _ = try Activity.request(attributes: attributes, contentState: state, pushType: nil)
        } catch {
            // Live Activities are optional; playback itself must continue if one cannot start.
        }
    }

    static func update(title: String, artist: String, isPlaying: Bool) async {
        let state = VinylPlaybackAttributes.ContentState(title: title, artist: artist, isPlaying: isPlaying)
        for activity in Activity<VinylPlaybackAttributes>.activities {
            await activity.update(using: state)
        }
    }

    // Uses the original iOS 16.1 API so older supported devices can end activities.
    static func end() async {
        for activity in Activity<VinylPlaybackAttributes>.activities {
            await activity.end(using: nil, dismissalPolicy: .immediate)
        }
    }
}
