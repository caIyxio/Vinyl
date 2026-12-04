import SwiftUI
import UIKit
import AVFoundation
import UniformTypeIdentifiers
import MediaPlayer
import Combine

struct LocalSong: Identifiable {
    let id: String
    let url: URL
    let title: String
    let artist: String
    let album: String?
    let artwork: UIImage?
}

@MainActor
private final class LocalMusicLibrary: ObservableObject {
    @Published private(set) var songs: [LocalSong] = []
    private let folderName = "Your Vinyl"

    func refresh() {
        let folder = musicFolder()
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        songs = urls
            .filter { ["mp3", "m4a", "aac", "wav", "aiff", "aif", "alac"].contains($0.pathExtension.lowercased()) }
            .map(makeSong)
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func importFiles(_ urls: [URL]) {
        let folder = musicFolder()
        for source in urls {
            let hasAccess = source.startAccessingSecurityScopedResource()
            defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }
            let destination = folder.appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(source.pathExtension.isEmpty ? "audio" : source.pathExtension)
            do {
                try FileManager.default.copyItem(at: source, to: destination)
            } catch {
                continue
            }
        }
        refresh()
    }

    private func musicFolder() -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = documents.appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func makeSong(url: URL) -> LocalSong {
        let asset = AVURLAsset(url: url)
        let metadata = asset.commonMetadata
        let title = metadata.first(where: { $0.commonKey == .commonKeyTitle })?.stringValue
            ?? url.deletingPathExtension().lastPathComponent
        let artist = metadata.first(where: { $0.commonKey == .commonKeyArtist })?.stringValue
            ?? "Unknown Artist"
        let album = metadata.first(where: { $0.commonKey == .commonKeyAlbumName })?.stringValue
        let artworkData = metadata.first(where: { $0.commonKey == .commonKeyArtwork })?.dataValue
        return LocalSong(
            id: url.lastPathComponent,
            url: url,
            title: title,
            artist: artist,
            album: album,
            artwork: artworkData.flatMap(UIImage.init(data:))
        )
    }
}

private struct LRCLIBRecord: Decodable {
    let id: Int
    let trackName: String
    let artistName: String
    let albumName: String?
    let duration: Double
    let instrumental: Bool?
    let plainLyrics: String?
    let syncedLyrics: String?
}

private struct LiriQoResponse: Decodable {
    let primary: LiriQoPrimary?
}

private struct LiriQoPrimary: Decodable {
    let timed: [LiriQoLine]?
    let words: [String: [LiriQoWord]]?
}

private struct LiriQoLine: Decodable {
    let id: Int?
    let start: Double
    let end: Double?
    let text: String
    let words: [LiriQoWord]?
}

private struct LiriQoWord: Decodable {
    let start: Double
    let end: Double?
    let text: String
}

struct VinylLyricWord: Identifiable {
    let id: Int
    let time: TimeInterval
    let end: TimeInterval?
    let text: String
}

struct VinylLyricLine: Identifiable {
    let id: Int
    let time: TimeInterval?
    let text: String
    let words: [VinylLyricWord]
}

private enum LyricsService {
    static func fetch(_ song: LocalSong, duration: Double) async throws -> (lines: [VinylLyricLine], duration: Double) {
        do {
            return try await LiriQoService.fetch(song, duration: duration)
        } catch {
            return try await LRCLIBService.fetch(song)
        }
    }
}

private enum LiriQoService {
    static func fetch(_ song: LocalSong, duration: Double) async throws -> (lines: [VinylLyricLine], duration: Double) {
        var components = URLComponents(string: "https://api.liriqo-alfarrizi.my.id/v1/lyrics")!
        components.queryItems = [
            URLQueryItem(name: "title", value: song.title),
            URLQueryItem(name: "artist", value: song.artist),
            URLQueryItem(name: "duration", value: String(Int(duration.rounded()))),
            URLQueryItem(name: "fast", value: "1")
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("Vinyl/1.0 (https://github.com/caIyxio/Vinyl)", forHTTPHeaderField: "User-Agent")
        request.setValue("com.cdename.vinyl", forHTTPHeaderField: "X-Client-ID")
        request.timeoutInterval = 25

        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        let payload = try JSONDecoder().decode(LiriQoResponse.self, from: data)
        guard let primary = payload.primary, let timed = primary.timed, !timed.isEmpty else {
            throw URLError(.fileDoesNotExist)
        }

        let lines = timed.enumerated().compactMap { index, source -> VinylLyricLine? in
            let text = source.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let sourceWords = source.words ?? source.id.flatMap { primary.words?[String($0)] } ?? []
            let words = sourceWords.enumerated().map { wordIndex, word in
                VinylLyricWord(
                    id: wordIndex,
                    time: word.start / 1000,
                    end: word.end.map { $0 / 1000 },
                    text: word.text
                )
            }
            return VinylLyricLine(
                id: index,
                time: source.start / 1000,
                text: text,
                words: words
            )
        }
        guard !lines.isEmpty else { throw URLError(.fileDoesNotExist) }
        return (lines, duration)
    }
}

private enum LRCLIBService {
    static func fetch(_ song: LocalSong) async throws -> (lines: [VinylLyricLine], duration: Double) {
        var c = URLComponents(string: "https://lrclib.net/api/search")!
        c.queryItems = [URLQueryItem(name: "track_name", value: song.title), URLQueryItem(name: "artist_name", value: song.artist)]
        var request = URLRequest(url: c.url!)
        request.setValue("Vinyl/1.0 (https://github.com/caIyxio/Vinyl)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let records = try JSONDecoder().decode([LRCLIBRecord].self, from: data)
        let title = normalize(song.title), artist = normalize(song.artist)
        let exact = records.filter { normalize($0.trackName) == title && normalize($0.artistName) == artist }
        let candidates = exact.isEmpty ? records : exact
        guard let record = candidates.max(by: { score($0, song) < score($1, song) }), record.instrumental != true else { throw URLError(.fileDoesNotExist) }
        var lines: [VinylLyricLine] = []
        if let lrc = record.syncedLyrics { lines = parse(lrc) }
        if lines.isEmpty, let plain = record.plainLyrics {
            lines = plain.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.enumerated().map {
                VinylLyricLine(id: $0.offset, time: nil, text: $0.element, words: [])
            }
        }
        guard !lines.isEmpty else { throw URLError(.fileDoesNotExist) }
        return (lines, record.duration)
    }

    private static func score(_ r: LRCLIBRecord, _ s: LocalSong) -> Int {
        (normalize(r.trackName) == normalize(s.title) ? 4 : 0) +
        (normalize(r.artistName) == normalize(s.artist) ? 4 : 0) +
        ((s.album != nil && normalize(r.albumName ?? "") == normalize(s.album ?? "")) ? 2 : 0) +
        (r.syncedLyrics == nil ? 0 : 1)
    }

    private static func normalize(_ value: String) -> String {
        let cleaned = value.lowercased().replacingOccurrences(
            of: #"\\s*\\((slowed|reverb|slowed \\+ reverb|nightcore|speed up)[^)]*\\)"#,
            with: "",
            options: .regularExpression
        )
        return cleaned.replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
    }

    // Enhanced LRC word markers are parsed only when the source actually provides them.
    private static func parseWords(_ value: String) -> [VinylLyricWord] {
        let pattern = #"<(\\d{1,2}):(\\d{2}(?:\\.\\d{1,3})?)>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let fullRange = NSRange(value.startIndex..., in: value)
        let matches = regex.matches(in: value, range: fullRange)
        guard !matches.isEmpty else { return [] }
        var words: [VinylLyricWord] = []
        for (index, match) in matches.enumerated() {
            guard let minuteRange = Range(match.range(at: 1), in: value),
                  let secondRange = Range(match.range(at: 2), in: value),
                  let markerRange = Range(match.range, in: value),
                  let minute = Double(value[minuteRange]),
                  let second = Double(value[secondRange]) else { continue }
            let contentStart = markerRange.upperBound
            let contentEnd: String.Index
            if index + 1 < matches.count, let nextRange = Range(matches[index + 1].range, in: value) {
                contentEnd = nextRange.lowerBound
            } else {
                contentEnd = value.endIndex
            }
            let word = String(value[contentStart..<contentEnd])
            guard !word.isEmpty else { continue }
            words.append(VinylLyricWord(id: words.count, time: minute * 60 + second, end: nil, text: word))
        }
        return words
    }

    private static func parse(_ value: String) -> [VinylLyricLine] {
        let pattern = #"\\[(\\d{1,2}):(\\d{2}(?:\\.\\d{1,3})?)\\]\\s*(.*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var result: [VinylLyricLine] = []
        for line in value.components(separatedBy: .newlines) {
            let range = NSRange(line.startIndex..., in: line)
            guard let m = regex.firstMatch(in: line, range: range),
                  let mr = Range(m.range(at: 1), in: line),
                  let sr = Range(m.range(at: 2), in: line),
                  let tr = Range(m.range(at: 3), in: line),
                  let min = Double(line[mr]), let sec = Double(line[sr]) else { continue }
            let lyricText = String(line[tr]).trimmingCharacters(in: .whitespaces)
            result.append(VinylLyricLine(
                id: result.count,
                time: min * 60 + sec,
                text: lyricText,
                words: parseWords(lyricText)
            ))
        }
        return result.sorted { ($0.time ?? 0) < ($1.time ?? 0) }
    }
}

@MainActor
final class LocalAudioPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var currentSong: LocalSong?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var songs: [LocalSong] = []
    @Published private(set) var lyricLines: [VinylLyricLine] = []
    @Published private(set) var lyricsLoaded = false
    @Published var errorMessage: String?
    @Published var isExpanded = false
    @Published var isShuffling = false

    private var audioPlayer: AVAudioPlayer?
    private var currentIndex: Int = 0
    private var progressTimer: AnyCancellable?
    private var remoteCommandsConfigured = false
    private var lyricsTask: Task<Void, Never>?
    private var lyricCatalogDuration: Double = 0
    var lyricCatalogDurationForDisplay: Double { lyricCatalogDuration }

    func play(_ song: LocalSong, from library: [LocalSong]) {
        songs = library
        guard let index = library.firstIndex(where: { $0.id == song.id }) else { return }
        currentIndex = index
        startCurrentSong()
    }

    func togglePlayback() {
        guard let audioPlayer else { return }
        if audioPlayer.isPlaying {
            audioPlayer.pause()
            isPlaying = false
            updateNowPlaying()
            updateLiveActivity()
        } else {
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                audioPlayer.play()
                isPlaying = true
                updateNowPlaying()
                updateLiveActivity()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func seek(to value: Double) {
        guard let audioPlayer else { return }
        audioPlayer.currentTime = min(max(value, 0), audioPlayer.duration)
        currentTime = audioPlayer.currentTime
        updateNowPlaying()
    }

    func seek(toLyric line: VinylLyricLine) {
        guard let lyricTime = line.time else { return }
        let scale = duration > 0 && lyricCatalogDuration > 0 ? duration / lyricCatalogDuration : 1
        seek(to: lyricTime * scale)
    }

    func playNext() {
        guard !songs.isEmpty else { return }
        if isShuffling && songs.count > 1 {
            var next = currentIndex
            while next == currentIndex { next = Int.random(in: songs.indices) }
            currentIndex = next
        } else {
            currentIndex = (currentIndex + 1) % songs.count
        }
        startCurrentSong()
    }

    func playPrevious() {
        guard !songs.isEmpty else { return }
        if currentTime > 3 {
            seek(to: 0)
        } else {
            currentIndex = (currentIndex - 1 + songs.count) % songs.count
            startCurrentSong()
        }
    }

    func stop() {
        audioPlayer?.stop()
        audioPlayer = nil
        isPlaying = false
        currentSong = nil
        isExpanded = false
        currentTime = 0
        duration = 0
        progressTimer?.cancel()
        lyricsTask?.cancel()
        lyricLines = []
        lyricsLoaded = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        if #available(iOS 16.1, *) {
            Task { await VinylPlaybackActivity.end() }
        }
    }

    private func startCurrentSong() {
        guard songs.indices.contains(currentIndex) else { return }
        let song = songs[currentIndex]
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)

            audioPlayer?.stop()
            let nextPlayer = try AVAudioPlayer(contentsOf: song.url)
            nextPlayer.delegate = self
            nextPlayer.prepareToPlay()
            guard nextPlayer.play() else {
                throw NSError(domain: "VinylPlayback", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "This audio file couldn't be played."
                ])
            }
            audioPlayer = nextPlayer
            currentSong = song
            currentTime = 0
            duration = nextPlayer.duration
            lyricLines = []
            lyricsLoaded = false
            lyricsTask?.cancel()
            lyricsTask = Task {
                do {
                    let result = try await LyricsService.fetch(song, duration: nextPlayer.duration)
                    guard !Task.isCancelled, currentSong?.id == song.id else { return }
                    lyricLines = result.lines
                    lyricCatalogDuration = result.duration
                    lyricsLoaded = !result.lines.isEmpty
                } catch {
                    guard !Task.isCancelled, currentSong?.id == song.id else { return }
                    lyricLines = []
                    lyricsLoaded = false
                }
            }
            isPlaying = true
            errorMessage = nil
            configureRemoteCommands()
            updateNowPlaying()
            startProgressUpdates()
            if #available(iOS 16.1, *) {
                Task {
                    await VinylPlaybackActivity.end()
                    await VinylPlaybackActivity.start(songID: song.id, title: song.title, artist: song.artist)
                }
            }
        } catch {
            errorMessage = "Couldn't play this file: \(error.localizedDescription)"
            isPlaying = false
        }
    }

    var activeLyricIndex: Int {
        let timed = lyricLines.enumerated().filter { $0.element.time != nil }
        guard !timed.isEmpty else { return -1 }
        let scale = lyricCatalogDuration > 0 && duration > 0 ? lyricCatalogDuration / duration : 1
        let t = currentTime * scale
        return timed.last(where: { ($0.element.time ?? .greatestFiniteMagnitude) <= t })?.offset ?? timed.first?.offset ?? -1
    }

    private func startProgressUpdates() {
        progressTimer?.cancel()
        progressTimer = Timer.publish(every: 0.35, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self, let player = self.audioPlayer else { return }
                self.currentTime = player.currentTime
                self.isPlaying = player.isPlaying
                self.updateNowPlaying()
            }
    }

    private func configureRemoteCommands() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.isPlaying else { return }
                self.togglePlayback()
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying else { return }
                self.togglePlayback()
            }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNext() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playPrevious() }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let song = currentSong else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let artwork = song.artwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: artwork.size) { _ in artwork }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func updateLiveActivity() {
        guard let song = currentSong else { return }
        if #available(iOS 16.1, *) {
            Task {
                await VinylPlaybackActivity.update(title: song.title, artist: song.artist, isPlaying: isPlaying)
            }
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        playNext()
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        errorMessage = error?.localizedDescription ?? "The audio file couldn't be decoded."
        isPlaying = false
    }
}

struct LocalLibraryHomeView: View {
    let safeAreaTop: CGFloat
    @ObservedObject var player: LocalAudioPlayer
    let artworkNamespace: Namespace.ID
    @StateObject private var library = LocalMusicLibrary()
    private let background = Color(red: 0.08, green: 0.06, blue: 0.12)

    var body: some View {
        ZStack {
            NavigationView {
                ZStack {
                    background.ignoresSafeArea()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Your library").font(.custom("PlusJakartaSans-Bold", size: 29)).foregroundColor(.white)
                                Text("Your music, kept on this device.").font(.custom("PlusJakartaSans-Regular", size: 13)).foregroundColor(.white.opacity(0.56))
                            }
                            NavigationLink(destination: YourVinylPlaylistView(library: library, player: player)) {
                                HStack(spacing: 15) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("Your Vinyl").font(.custom("PlusJakartaSans-SemiBold", size: 17)).foregroundColor(.white)
                                        Text("\(library.songs.count) songs · On this device").font(.custom("PlusJakartaSans-Regular", size: 12)).foregroundColor(.white.opacity(0.55))
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundColor(.white.opacity(0.4))
                                }
                                .padding(18).background(.white.opacity(0.065))
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, safeAreaTop + 10)
                    }
                }
                .navigationBarHidden(true)
            }
            .navigationViewStyle(StackNavigationViewStyle())

        }
        .onAppear { library.refresh() }
        .environment(\.font, .custom("PlusJakartaSans-Regular", size: 14))
    }
}

private struct MiniVinylPlayer: View {
    let song: LocalSong
    let isPlaying: Bool
    let artworkNamespace: Namespace.ID
    let expand: () -> Void
    let toggle: () -> Void
    var body: some View {
        HStack(spacing: 11) {
            Button(action: expand) {
                artwork.frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }.buttonStyle(.plain)
            Button(action: expand) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.title).font(.custom("PlusJakartaSans-SemiBold", size: 12)).foregroundColor(.white).lineLimit(1)
                    Text(song.artist).font(.custom("PlusJakartaSans-Regular", size: 10)).foregroundColor(.white.opacity(0.58)).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button(action: toggle) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                    .frame(width: 42, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .padding(8)
        .background(Color(red: 0.13, green: 0.10, blue: 0.19))
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(.white.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
    }
    @ViewBuilder private var artwork: some View {
        if let image = song.artwork {
            Image(uiImage: image).resizable().scaledToFill()
                .matchedGeometryEffect(id: "vinyl-player-artwork", in: artworkNamespace)
        } else {
            RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.08))
                .overlay { Image(systemName: "waveform").foregroundColor(.white.opacity(0.5)) }
                .matchedGeometryEffect(id: "vinyl-player-artwork", in: artworkNamespace)
        }
    }
}

private struct AirPlayRouteButton: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView()
        view.showsVolumeSlider = false
        view.showsRouteButton = true
        view.tintColor = .white
        return view
    }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

private struct YourVinylPlaylistView: View {
    @ObservedObject var library: LocalMusicLibrary
    @ObservedObject var player: LocalAudioPlayer
    @State private var showingImporter = false
    @State private var importError: String?

    private let background = Color(red: 0.08, green: 0.06, blue: 0.12)

    var body: some View {
        ZStack {
            background.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("PLAYLIST")
                            .font(.custom("PlusJakartaSans-SemiBold", size: 10))
                            .tracking(1.4)
                            .foregroundColor(.white.opacity(0.48))
                        Text("Your Vinyl")
                            .font(.custom("PlusJakartaSans-Bold", size: 27))
                            .foregroundColor(.white)
                        Text("\(library.songs.count) songs")
                            .font(.custom("PlusJakartaSans-Regular", size: 12))
                            .foregroundColor(.white.opacity(0.58))
                    }
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 22)

                HStack {
                    Text("Songs")
                        .font(.custom("PlusJakartaSans-SemiBold", size: 16))
                        .foregroundColor(.white)
                    Spacer()
                    Button { showingImporter = true } label: {
                        Label("Add songs", systemImage: "plus")
                            .font(.custom("PlusJakartaSans-SemiBold", size: 12))
                            .foregroundColor(.white)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)

                if library.songs.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 34, weight: .light))
                            .foregroundColor(.white.opacity(0.45))
                        Text("Your playlist is empty")
                            .font(.custom("PlusJakartaSans-SemiBold", size: 15))
                            .foregroundColor(.white)
                        Text("Import audio files to keep your music available locally.")
                            .font(.custom("PlusJakartaSans-Regular", size: 12))
                            .foregroundColor(.white.opacity(0.5))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 260)
                        Button("Import music") { showingImporter = true }
                            .font(.custom("PlusJakartaSans-SemiBold", size: 13))
                            .foregroundColor(.black)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 11)
                            .background(Color.white)
                            .clipShape(Capsule())
                            .padding(.top, 5)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(library.songs) { song in
                                Button {
                                    player.play(song, from: library.songs)
                                    withAnimation(.spring(response: 0.48, dampingFraction: 0.88)) { player.isExpanded = true }
                                } label: {
                                    HStack(spacing: 13) {
                                        Group {
                                            if let artwork = song.artwork {
                                                Image(uiImage: artwork)
                                                    .resizable()
                                                    .scaledToFill()
                                            } else {
                                                RoundedRectangle(cornerRadius: 9)
                                                    .fill(.white.opacity(0.08))
                                                    .overlay {
                                                        Image(systemName: "waveform")
                                                            .font(.system(size: 17))
                                                            .foregroundColor(.white.opacity(0.48))
                                                    }
                                            }
                                        }
                                        .frame(width: 48, height: 48)
                                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(song.title)
                                                .font(.custom("PlusJakartaSans-SemiBold", size: 13))
                                                .foregroundColor(.white)
                                                .lineLimit(1)
                                            Text(song.artist)
                                                .font(.custom("PlusJakartaSans-Regular", size: 11))
                                                .foregroundColor(.white.opacity(0.55))
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        if player.currentSong?.id == song.id && player.isPlaying {
                                            Image(systemName: "waveform")
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundColor(.white.opacity(0.8))
                                        } else {
                                            Image(systemName: "play")
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundColor(.white.opacity(0.45))
                                        }
                                    }
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 8)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if let importError {
                    Text(importError)
                        .font(.custom("PlusJakartaSans-Regular", size: 11))
                        .foregroundColor(.red.opacity(0.9))
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                }
            }
        }
        .navigationTitle("Your Vinyl")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showingImporter = true } label: {
                    Image(systemName: "plus").foregroundColor(.white)
                }
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                library.importFiles(urls)
                importError = nil
            case .failure(let error):
                importError = error.localizedDescription
            }
        }
        .onAppear { library.refresh() }
    }
}

private struct VinylPlayerView: View {
    @ObservedObject var player: LocalAudioPlayer
    let artworkNamespace: Namespace.ID
    let safeAreaTop: CGFloat
    @State private var sliderValue: Double = 0
    @State private var showingQueue = false
    @State private var showingLyrics = true

    private let background = Color(red: 0.08, green: 0.06, blue: 0.12)

    var body: some View {
        GeometryReader { geometry in
            let isLandscape = geometry.size.width > geometry.size.height

            ZStack {
                background.ignoresSafeArea()

                if let artwork = player.currentSong?.artwork {
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .blur(radius: 9)
                        .ignoresSafeArea()

                    Color.black.opacity(0.46)
                        .ignoresSafeArea()
                }

                if isLandscape {
                    landscapeLayout(size: geometry.size)
                } else {
                    portraitLayout
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .background(background.ignoresSafeArea())
        }
        .ignoresSafeArea(.container, edges: .all)
        .onAppear {
            AppDelegate.setPlayerLandscapeEnabled(player.isExpanded)
        }
        .onChange(of: player.isExpanded) { expanded in
            AppDelegate.setPlayerLandscapeEnabled(expanded)
        }
        .onReceive(Timer.publish(every: 0.3, on: .main, in: .common).autoconnect()) { _ in
            sliderValue = player.currentTime
        }
    }

    private var portraitLayout: some View {
        VStack(spacing: 0) {
            playerHeader
                .padding(.bottom, 30)

            Spacer(minLength: 12)

            ZStack(alignment: .bottomLeading) {
                artworkView

                if player.lyricsLoaded {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.58)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: 132)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    portraitLyricOverlay
                        .padding(16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
            .frame(maxWidth: 300)
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            Spacer(minLength: 28)

            trackInformation(compact: false)
                .frame(maxWidth: .infinity, alignment: .leading)

            playbackProgress(compact: false)

            playbackControls
                .padding(.top, 28)

            errorLabel

            Spacer(minLength: 24)
        }
        .padding(.horizontal, 26)
        .padding(.top, max(safeAreaTop, 58) + 4)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func landscapeLayout(size: CGSize) -> some View {
        let artworkSide = min(size.height * 0.82, size.width * 0.40)
        let lyricsMode = player.lyricsLoaded && showingLyrics

        return HStack(alignment: .center, spacing: max(26, size.width * 0.04)) {
            artworkView
                .frame(width: artworkSide, height: artworkSide)
                .aspectRatio(1, contentMode: .fit)

            VStack(alignment: .leading, spacing: 0) {
                trackInformation(compact: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if lyricsMode {
                    Spacer(minLength: 12)
                    lyricOverlay(landscape: true)
                        .frame(maxWidth: .infinity, maxHeight: size.height * 0.40, alignment: .leading)
                    Spacer(minLength: 10)
                } else {
                    Spacer(minLength: 16)
                    playbackProgress(compact: false)
                    Spacer(minLength: 8)
                    HStack(spacing: 38) {
                        Button { player.playPrevious() } label: {
                            Image(systemName: "backward.end.fill")
                                .font(.system(size: 22, weight: .medium))
                        }
                        Button { player.togglePlayback() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 23, weight: .bold))
                                .foregroundColor(background)
                                .frame(width: 58, height: 58)
                                .background(.white, in: Circle())
                        }
                        Button { player.playNext() } label: {
                            Image(systemName: "forward.end.fill")
                                .font(.system(size: 22, weight: .medium))
                        }
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    Spacer(minLength: 12)
                }

                playbackProgress(compact: true)
                    .opacity(lyricsMode ? 1 : 0)
                    .frame(height: lyricsMode ? nil : 0)

                HStack(spacing: 0) {
                    Button { showingLyrics.toggle() } label: {
                        Image(systemName: "quote.bubble.fill")
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 44, height: 44)
                            .background(showingLyrics ? .white.opacity(0.18) : .clear, in: Circle())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    AirPlayRouteButton()
                        .frame(width: 44, height: 44)
                    Spacer()
                    Button { showingQueue = true } label: {
                        Image(systemName: "text.line.first.and.arrowtriangle.forward")
                            .font(.system(size: 20, weight: .medium))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button { player.isShuffling.toggle() } label: {
                        Image(systemName: "shuffle")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundColor(player.isShuffling ? .white : .white.opacity(0.48))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                }
                .foregroundColor(.white.opacity(0.9))
                .padding(.top, lyricsMode ? 0 : 8)

                if lyricsMode {
                    landscapePlaybackControls(large: true)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 6)
                }

                errorLabel
            }
            .frame(maxWidth: 560, maxHeight: .infinity)
        }
        .frame(maxWidth: 1320, maxHeight: .infinity)
        .padding(.horizontal, max(size.width * 0.065, 24))
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .contentShape(Rectangle())
        .sheet(isPresented: $showingQueue) {
            NavigationView {
                List {
                    ForEach(player.songs) { song in
                        Button {
                            player.play(song, from: player.songs)
                            showingQueue = false
                        } label: {
                            HStack(spacing: 12) {
                                if let image = song.artwork {
                                    Image(uiImage: image).resizable().scaledToFill()
                                        .frame(width: 42, height: 42)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(song.title).foregroundColor(.primary)
                                    Text(song.artist).font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                if player.currentSong?.id == song.id {
                                    Image(systemName: "waveform").foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
                .navigationTitle("Up Next")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Done") { showingQueue = false }
                    }
                }
            }
            .preferredColorScheme(.dark)
        }
        .gesture(
            DragGesture(minimumDistance: 28)
                .onEnded { value in
                    if value.translation.height > 65 &&
                        abs(value.translation.height) > abs(value.translation.width) {
                        withAnimation(.spring(response: 0.48, dampingFraction: 0.88)) {
                            player.isExpanded = false
                        }
                    }
                }
        )
    }

    private var playerHeader: some View {
        HStack {
            Button {
                withAnimation(.spring(response: 0.48, dampingFraction: 0.88)) { player.isExpanded = false }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)

            Spacer()

            Text("Now playing")
                .font(.custom("PlusJakartaSans-SemiBold", size: 12))
                .foregroundColor(.white.opacity(0.58))

            Spacer()

            Button {
                player.stop()
                player.isExpanded = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.7))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
        }
    }

    private var artworkView: some View {
        Group {
            if let artwork = player.currentSong?.artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.white.opacity(0.07))
                    .overlay {
                        Image(systemName: "waveform")
                            .font(.system(size: 58, weight: .light))
                            .foregroundColor(.white.opacity(0.42))
                    }
            }
        }
        .matchedGeometryEffect(id: "vinyl-player-artwork", in: artworkNamespace)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func trackInformation(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 6) {
            Text(player.currentSong?.title ?? "Nothing playing")
                .font(.custom("PlusJakartaSans-Bold", size: compact ? (player.lyricsLoaded ? 21 : 17) : 22))
                .foregroundColor(.white)
                .lineLimit(1)
            Text(player.currentSong?.artist ?? "Choose a song from Your Vinyl")
                .font(.custom("PlusJakartaSans-Regular", size: compact ? (player.lyricsLoaded ? 14 : 11) : 14))
                .foregroundColor(.white.opacity(0.58))
                .lineLimit(1)
        }
    }

    private func playbackProgress(compact: Bool) -> some View {
        VStack(spacing: compact ? 0 : 4) {
            Slider(
                value: Binding(
                    get: { min(player.currentTime, max(player.duration, 0)) },
                    set: { player.seek(to: $0) }
                ),
                in: 0...max(player.duration, 1)
            )
            .tint(.white)
            .controlSize(compact ? .mini : .regular)
            .frame(height: compact ? 24 : nil)

            HStack {
                Text(timeString(player.currentTime))
                Spacer()
                Text("-\(timeString(max(player.duration - player.currentTime, 0)))")
            }
            .font(.custom("PlusJakartaSans-Regular", size: compact ? 9 : 10))
            .foregroundColor(.white.opacity(0.45))
        }
        .padding(.top, compact ? 1 : 12)
    }

    private var portraitLyricOverlay: some View {
        let active = player.activeLyricIndex
        let visible = active >= 0
            ? Array(player.lyricLines.enumerated().filter { $0.offset == active - 1 || $0.offset == active || $0.offset == active + 1 })
            : Array(player.lyricLines.prefix(3).enumerated())
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(visible, id: \.element.id) { index, line in
                Text(line.text)
                    .font(.custom("PlusJakartaSans-Bold", size: 15))
                    .foregroundColor(index == active ? .white : .gray)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                                        .scaleEffect(index == active || active < 0 ? 1 : 0.88, anchor: .leading)
                    .opacity(index == active || active < 0 ? 1 : 0.62)
                    .animation(.easeInOut(duration: 0.48), value: active)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .allowsHitTesting(false)
    }

    private func karaokeText(for line: VinylLyricLine, isActiveLine: Bool) -> Text {
        guard isActiveLine, !line.words.isEmpty else {
            return Text(line.text).foregroundColor(isActiveLine ? .white : .gray)
        }
        let scale = player.duration > 0 && player.lyricCatalogDurationForDisplay > 0
            ? player.lyricCatalogDurationForDisplay / player.duration : 1
        let catalogTime = player.currentTime * scale
        let activeWord = line.words.firstIndex(where: { word in
            word.time <= catalogTime && (word.end.map { catalogTime < $0 } ?? false)
        }) ?? line.words.lastIndex(where: { $0.time <= catalogTime })
        return line.words.enumerated().reduce(Text("")) { result, item in
            let color: Color
            if item.offset == activeWord {
                color = .white
            } else if let activeWord, item.offset < activeWord {
                color = .white.opacity(0.78)
            } else {
                color = .gray
            }
            return result + Text(item.element.text).foregroundColor(color)
        }
    }

    private func lyricOverlay(landscape: Bool) -> some View {
        let active = player.activeLyricIndex
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(player.lyricLines.enumerated()), id: \.element.id) { index, line in
                        let distance = abs(index - active)
                        let lyricBlur = distance == 0 ? 0 : min(2.2 + CGFloat(distance - 1) * 2.6, 8.0)
                        let lyricOpacity = distance == 0 ? 1.0 : (index < active
                            ? max(0.12, 0.34 - Double(distance - 1) * 0.09)
                            : max(0.18, 0.58 - Double(distance - 1) * 0.13))
                        Button {
                            guard line.time != nil else { return }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            player.seek(toLyric: line)
                        } label: {
                            karaokeText(for: line, isActiveLine: index == active)
                                .font(.custom("PlusJakartaSans-Bold", size: landscape ? 28 : 17))
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .scaleEffect(index == active ? 1 : (distance == 1 ? 0.96 : 0.90), anchor: .leading)
                                .opacity(lyricOpacity)
                                .blur(radius: lyricBlur)
                                .animation(.easeInOut(duration: 0.42), value: active)
                        }
                        .buttonStyle(.plain)
                        .disabled(line.time == nil)
                        .id(index)
                    }
                }.padding(.vertical, 8)
            }
            .onChange(of: active) { next in
                guard next >= 0 else { return }
                withAnimation(.easeInOut(duration: 0.42)) { proxy.scrollTo(next, anchor: .center) }
            }
            .onAppear { if active >= 0 { proxy.scrollTo(active, anchor: .center) } }
        }
    }

    private func landscapePlaybackControls(large: Bool) -> some View {
        HStack(spacing: large ? 34 : 25) {
            Button { player.playPrevious() } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: large ? 19 : 15, weight: .semibold))
                    .frame(width: large ? 38 : 28, height: large ? 38 : 28)
                    .contentShape(Rectangle())
            }
            Button { player.togglePlayback() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: large ? 18 : 14, weight: .bold))
                    .foregroundColor(background)
                    .frame(width: large ? 46 : 34, height: large ? 46 : 34)
                    .background(Color.white, in: Circle())
            }
            Button { player.playNext() } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: large ? 19 : 15, weight: .semibold))
                    .frame(width: large ? 38 : 28, height: large ? 38 : 28)
                    .contentShape(Rectangle())
            }
        }
        .foregroundColor(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var playbackControls: some View {
        HStack(spacing: 42) {
            Button { player.playPrevious() } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 23))
            }
            Button { player.togglePlayback() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundColor(background)
                    .frame(width: 66, height: 66)
                    .background(Color.white, in: Circle())
            }
            Button { player.playNext() } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 23))
            }
        }
        .foregroundColor(.white)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var errorLabel: some View {
        if let error = player.errorMessage {
            Text(error)
                .font(.custom("PlusJakartaSans-Regular", size: 11))
                .foregroundColor(.red.opacity(0.9))
                .multilineTextAlignment(.center)
                .padding(.top, 12)
        }
    }

    private func timeString(_ time: TimeInterval) -> String {
        guard time.isFinite else { return "0:00" }
        let seconds = max(0, Int(time))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

struct GlobalVinylPlayerOverlay: View {
    @ObservedObject var player: LocalAudioPlayer
    let artworkNamespace: Namespace.ID
    let safeAreaTop: CGFloat
    let bottomInset: CGFloat

    var body: some View {
        ZStack(alignment: .bottom) {
            if let song = player.currentSong, !player.isExpanded {
                MiniVinylPlayer(song: song, isPlaying: player.isPlaying,
                    artworkNamespace: artworkNamespace,
                    expand: {
                        withAnimation(.spring(response: 0.48, dampingFraction: 0.88)) {
                            player.isExpanded = true
                        }
                    }, toggle: { player.togglePlayback() })
                    .padding(.horizontal, 14)
                    .padding(.bottom, max(bottomInset, 34) + 52)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(2)
            }
            if player.isExpanded {
                VinylPlayerView(player: player, artworkNamespace: artworkNamespace,
                    safeAreaTop: safeAreaTop)
                    .zIndex(3)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.96, anchor: .bottom).combined(with: .opacity),
                        removal: .scale(scale: 0.96, anchor: .bottom).combined(with: .opacity)
                    ))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(.spring(response: 0.48, dampingFraction: 0.88), value: player.isExpanded)
    }
}
