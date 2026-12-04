import ActivityKit
import Foundation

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
        let content = ActivityContent(state: state, staleDate: nil)
        do {
            _ = try Activity.request(attributes: attributes, content: content, pushType: nil)
        } catch {
            // Live Activities are optional; playback itself must continue if one cannot start.
        }
    }

    static func update(title: String, artist: String, isPlaying: Bool) async {
        let state = VinylPlaybackAttributes.ContentState(title: title, artist: artist, isPlaying: isPlaying)
        let content = ActivityContent(state: state, staleDate: nil)
        for activity in Activity<VinylPlaybackAttributes>.activities {
            await activity.update(content)
        }
    }

    static func end() async {
        for activity in Activity<VinylPlaybackAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
