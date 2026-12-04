import SwiftUI
import UIKit
import AVFoundation
import UniformTypeIdentifiers

// Imported audio is copied into the app sandbox; playback controls are added with the player UI.\nprivate struct LocalSong: Identifiable {
    let id: String
    let url: URL
    let title: String
    let artist: String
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
            .filter { ["mp3", "m4a", "aac", "wav", "aiff", "aif", "alac", "flac"].contains($0.pathExtension.lowercased()) }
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
        let artworkData = metadata.first(where: { $0.commonKey == .commonKeyArtwork })?.dataValue
        let artwork = artworkData.flatMap(UIImage.init(data:))
        return LocalSong(id: url.lastPathComponent, url: url, title: title, artist: artist, artwork: artwork)
    }
}

struct LocalLibraryHomeView: View {
    @StateObject private var library = LocalMusicLibrary()

    var body: some View {
        NavigationView {
            ZStack {
                Color(red: 0.08, green: 0.06, blue: 0.12).ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Your library")
                                .font(.custom("PlusJakartaSans-Bold", size: 29))
                                .foregroundColor(.white)
                            Text("Your music, kept on this device.")
                                .font(.custom("PlusJakartaSans-Regular", size: 13))
                                .foregroundColor(.white.opacity(0.56))
                        }
                        NavigationLink(destination: YourVinylPlaylistView(library: library)) {
                                HStack(spacing: 15) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                                            .fill(LinearGradient(colors: [
                                                Color(red: 43.0 / 255.0, green: 27.0 / 255.0, blue: 74.0 / 255.0),
                                                Color(red: 232.0 / 255.0, green: 85.0 / 255.0, blue: 74.0 / 255.0)
                                            ], startPoint: .topLeading, endPoint: .bottomTrailing))
                                        Image(systemName: "music.note")
                                            .font(.system(size: 25, weight: .medium))
                                            .foregroundColor(.white)
                                    }
                                    .frame(width: 66, height: 66)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("Your Vinyl")
                                            .font(.custom("PlusJakartaSans-SemiBold", size: 16))
                                            .foregroundColor(.white)
                                        Text("\(library.songs.count) songs · On this device")
                                            .font(.custom("PlusJakartaSans-Regular", size: 12))
                                            .foregroundColor(.white.opacity(0.55))
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.4))
                                }
                                .padding(14)
                                .background(.white.opacity(0.065))
                                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(20)
                }
            }
            .navigationBarHidden(true)
        }
        .onAppear { library.refresh() }
        .environment(\.font, .custom("PlusJakartaSans-Regular", size: 14))
    }
}

private struct YourVinylPlaylistView: View {
    @ObservedObject var library: LocalMusicLibrary
    @State private var showingImporter = false
    @State private var importError: String?

    var body: some View {
        ZStack {
            Color(red: 0.08, green: 0.06, blue: 0.12).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 15) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(LinearGradient(colors: [
                                Color(red: 43/255, green: 27/255, blue: 74/255),
                                Color(red: 232/255, green: 85/255, blue: 74/255)
                            ], startPoint: .topLeading, endPoint: .bottomTrailing))
                        Image(systemName: "music.note")
                            .font(.system(size: 34, weight: .medium))
                            .foregroundColor(.white)
                    }
                    .frame(width: 104, height: 104)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("PLAYLIST")
                            .font(.custom("PlusJakartaSans-SemiBold", size: 10))
                            .tracking(1.4)
                            .foregroundColor(.white.opacity(0.48))
                        Text("Your Vinyl")
                            .font(.custom("PlusJakartaSans-Bold", size: 25))
                            .foregroundColor(.white)
                        Text("\(library.songs.count) songs")
                            .font(.custom("PlusJakartaSans-Regular", size: 12))
                            .foregroundColor(.white.opacity(0.58))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 22)

                HStack {
                    Text("Songs")
                        .font(.custom("PlusJakartaSans-SemiBold", size: 16))
                        .foregroundColor(.white)
                    Spacer()
                    Button {
                        showingImporter = true
                    } label: {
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
                                HStack(spacing: 13) {
                                    Group {
                                        if let artwork = song.artwork {
                                            Image(uiImage: artwork)
                                                .resizable()
                                                .scaledToFill()
                                        } else {
                                            ZStack {
                                                RoundedRectangle(cornerRadius: 9)
                                                    .fill(.white.opacity(0.08))
                                                Image(systemName: "music.note")
                                                    .font(.system(size: 18))
                                                    .foregroundColor(.white.opacity(0.55))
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
                                    Image(systemName: "ellipsis")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.45))
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 8)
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
                    Image(systemName: "plus")
                        .foregroundColor(.white)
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
